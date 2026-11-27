import os
import re
import json
import datetime
import requests

DEEPSEEK_API_KEY = os.environ.get("DEEPSEEK_API_KEY")
SERPER_API_KEY = os.environ.get("SERPER_API_KEY")

SEASONS_CYCLE = ["Summer", "Autumn", "Winter", "Spring"]


def get_calendar_context(today: datetime.date | None = None) -> dict:
    """Вычисляет номер серии, номер недели и название сезона от старта Series 6."""
    if today is None:
        today = datetime.date.today()

    start_date = datetime.date(2026, 10, 8)
    days_diff = max(0, (today - start_date).days)
    total_weeks = days_diff // 7

    series_num = 6 + (total_weeks // 4)
    week_num = (total_weeks % 4) + 1
    season_name = SEASONS_CYCLE[(week_num - 1) % 4]

    return {
        "date_str": today.strftime("%Y-%m-%d"),
        "series_num": series_num,
        "week_num": week_num,
        "season_name": season_name,
    }


def serper_search(query: str, num: int = 5) -> str:
    """Выполняет поисковый запрос через Serper API и собирает текстовый контекст."""
    url = "https://google.serper.dev/search"
    headers = {
        "X-API-KEY": SERPER_API_KEY,
        "Content-Type": "application/json",
    }
    payload = json.dumps({
        "q": query,
        "num": num,
        "gl": "us",
        "hl": "en",
    })

    try:
        resp = requests.post(url, headers=headers, data=payload, timeout=15)
        if resp.status_code != 200:
            print(f"[Serper] HTTP {resp.status_code} для запроса: {query}")
            return ""

        data = resp.json()
        chunks = []

        if isinstance(data.get("answerBox"), dict):
            box = data["answerBox"]
            title = box.get("title", "")
            snippet = box.get("snippet", "") or box.get("answer", "")
            if title or snippet:
                chunks.append(f"ANSWER BOX: {title} - {snippet}")

        for item in data.get("organic", []):
            if isinstance(item, dict):
                title = item.get("title", "")
                snippet = item.get("snippet", "")
                link = item.get("link", "")
                chunks.append(f"RESULT: {title} | {snippet} ({link})")

        return "\n".join(chunks)
    except Exception as e:
        print(f"[Serper] Ошибка запроса '{query}': {e}")
        return ""


def step_1_collect_search_data(ctx: dict) -> str:
    """ЭТАП 1: Сбор актуальной информации через Serper под вычисленный сезон и серию."""
    if not SERPER_API_KEY:
        print("Ошибка: не задан SERPER_API_KEY.")
        return ""

    s_num = ctx["series_num"]
    season = ctx["season_name"]
    date_str = ctx["date_str"]

    queries = [
        f"Forza Horizon 6 Series {s_num} {season} festival playlist rewards",
        f"Forza Horizon 6 Series {s_num} {season} breakdown rewards reddit",
        f"Forza Horizon 6 Series {s_num} rewards {date_str[:7]}",
    ]

    print(f"[ЭТАП 1] Поиск данных для Series {s_num}, сезон: {season} ({date_str})...")
    collected = []
    for q in queries:
        res = serper_search(q, num=5)
        if res:
            collected.append(f"--- QUERY: {q} ---\n{res}")

    return "\n\n".join(collected)


def normalize_series_reward_fields(parsed: dict) -> dict:
    """Заполняет series_rewards_80pts.name и series_rewards_160pts.name из series_rewards, если они пустые."""
    for key in ("series_rewards_80pts", "series_rewards_160pts"):
        if not isinstance(parsed.get(key), dict):
            parsed[key] = {"name": "", "est_value": "цены нет"}
        elif "est_value" not in parsed[key] or not parsed[key]["est_value"]:
            parsed[key]["est_value"] = "цены нет"

    r1 = str(parsed["series_rewards_80pts"].get("name") or "").strip()
    r2 = str(parsed["series_rewards_160pts"].get("name") or "").strip()
    raw_series = str(parsed.get("series_rewards") or "").strip()

    if raw_series and (not r1 or not r2):
        parts = [p.strip() for p in re.split(r"\s*(?:\band\b|,|/|\+|;)\s*", raw_series, flags=re.IGNORECASE) if p.strip()]
        cleaned = []
        for p in parts:
            item = re.sub(r"^\s*\d+\s*pts?\s*[:\-–—]?\s*", "", p, flags=re.IGNORECASE).strip()
            if item:
                cleaned.append(item)

        if not r1 and len(cleaned) >= 1:
            parsed["series_rewards_80pts"]["name"] = cleaned[0]
        if not r2 and len(cleaned) >= 2:
            parsed["series_rewards_160pts"]["name"] = cleaned[1]

    return parsed


def step_2_parse_with_deepseek(ctx: dict, search_text: str) -> dict | None:
    """ЭТАП 2: Формирование итогового JSON через DeepSeek на основе найденных данных."""
    if not DEEPSEEK_API_KEY:
        print("Ошибка: не задан DEEPSEEK_API_KEY.")
        return None

    url = "https://api.deepseek.com/chat/completions"
    headers = {
        "Content-Type": "application/json",
        "Authorization": f"Bearer {DEEPSEEK_API_KEY}",
    }

    prompt = f"""
Current date: {ctx["date_str"]}.
Expected calendar position: Series {ctx["series_num"]}, Week {ctx["week_num"]}, Season: {ctx["season_name"]}.

You are a data extractor for Forza Horizon 6.
Using ONLY the search snippets below, extract the festival playlist data for Series {ctx["series_num"]} and season "{ctx["season_name"]}".

Search Snippets:
{search_text}

Return a JSON object with this exact schema:
{{
  "current_season": "{ctx["season_name"]}",
  "series_number": "Series {ctx["series_num"]}",
  "series_rewards": "<string with series rewards if present in snippets, otherwise empty string>",
  "series_rewards_80pts": {{"name": "<first series reward car name if present, regardless of points threshold such as 60 or 80 pts, else ''>", "est_value": "цены нет"}},
  "series_rewards_160pts": {{"name": "<second series reward car name if present, regardless of points threshold such as 120 or 160 pts, else ''>", "est_value": "цены нет"}},
  "cars_20pts": [{{"name": "<car name for first/lower seasonal points tier, e.g. 15 or 20 pts>", "est_value": "цены нет"}}],
  "cars_40pts": [{{"name": "<car name for second/higher seasonal points tier, e.g. 30 or 40 pts>", "est_value": "цены нет"}}],
  "trading_advice": "<short trading tip in Russian for {ctx["season_name"]} of Series {ctx["series_num"]}>"
}}

Rules:
1. Output ONLY raw valid JSON. No markdown fences (```), no explanations.
2. Do NOT invent or copy cars from unrelated weeks if not supported by the snippets.
3. Populate series_rewards_80pts.name and series_rewards_160pts.name with the two series reward cars whenever they appear in the snippets, even if the game uses 60/120 or other point thresholds.
4. Keep "est_value" as "цены нет" unless an explicit credit value is stated in the snippets.
"""

    print("[ЭТАП 2] Обработка результатов поиска через DeepSeek...")
    try:
        resp = requests.post(
            url,
            headers=headers,
            json={
                "model": "deepseek-chat",
                "messages": [
                    {"role": "system", "content": "You output strictly valid JSON objects without markdown."},
                    {"role": "user", "content": prompt},
                ],
                "temperature": 0.1,
            },
            timeout=30,
        )
        if resp.status_code != 200:
            print(f"[ЭТАП 2] Ошибка DeepSeek API: {resp.status_code} - {resp.text}")
            return None

        raw_content = resp.json()["choices"][0]["message"]["content"].strip()
        if raw_content.startswith("```json"):
            raw_content = raw_content[7:]
        elif raw_content.startswith("```"):
            raw_content = raw_content[3:]
        if raw_content.endswith("```"):
            raw_content = raw_content[:-3]

        parsed = json.loads(raw_content.strip())
        if isinstance(parsed, dict):
            parsed["current_season"] = ctx["season_name"]
            return normalize_series_reward_fields(parsed)
    except Exception as e:
        print(f"[ЭТАП 2] Ошибка разбора ответа DeepSeek: {e}")

    return None


if __name__ == "__main__":
    calendar_ctx = get_calendar_context()
    search_context = step_1_collect_search_data(calendar_ctx)

    if not search_context:
        print("Критическая ошибка: Serper не вернул данных.")
        raise SystemExit(1)

    playlist_data = step_2_parse_with_deepseek(calendar_ctx, search_context)

    if not playlist_data or "series_number" not in playlist_data:
        print("Критическая ошибка: DeepSeek не вернул валидный JSON.")
        raise SystemExit(1)

    playlist_data["last_updated"] = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")

    with open("playlist.json", "w", encoding="utf-8") as f:
        json.dump(playlist_data, f, ensure_ascii=False, indent=2)

    print("playlist.json успешно обновлен через Serper + DeepSeek!")
