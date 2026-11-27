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


def serper_search(query: str, num: int = 6) -> str:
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
    """ЭТАП 1: Точечный сбор данных через Serper под текущую серию, неделю и сезон."""
    if not SERPER_API_KEY:
        print("Ошибка: не задан SERPER_API_KEY.")
        return ""

    s_num = ctx["series_num"]
    w_num = ctx["week_num"]
    season = ctx["season_name"]
    month_year = ctx["date_str"][:7]

    queries = [
        f"Forza Horizon 6 Series {s_num} {season} festival playlist rewards",
        f"Forza Horizon 6 Series {s_num} Week {w_num} {season} breakdown rewards",
        f"site:reddit.com/r/ForzaHorizon Forza Horizon 6 Series {s_num} {season} rewards",
        f"Forza Horizon 6 Series {s_num} series rewards {month_year}",
    ]

    print(f"[ЭТАП 1] Поиск данных для Series {s_num}, Week {w_num}, сезон: {season}...")
    collected = []
    for q in queries:
        res = serper_search(q, num=6)
        if res:
            collected.append(f"--- QUERY: {q} ---\n{res}")

    return "\n\n".join(collected)


def clean_car_name(raw_name: str) -> str:
    """Убирает лишние пометки очков и скобки с типом награды из названия авто."""
    name = str(raw_name or "").strip()
    name = re.sub(r"\s*\([^)]*(?:pts|reward|series|season)[^)]*\)\s*", " ", name, flags=re.IGNORECASE)
    name = re.sub(r"^\s*\d+\s*pts?\s*[:\-–—]?\s*", "", name, flags=re.IGNORECASE)
    name = re.sub(r"\s{2,}", " ", name).strip(" ,;-–—")
    return name


def normalize_car_list(items: object, fallback_name: str = "") -> list[dict]:
    """Приводит список машин к чистому виду [{'name': ..., 'est_value': ...}]."""
    result = []
    if isinstance(items, list):
        for entry in items:
            if isinstance(entry, dict):
                car_name = clean_car_name(entry.get("name", ""))
                est_val = str(entry.get("est_value") or "цены нет").strip() or "цены нет"
                if car_name and car_name.lower() not in {x["name"].lower() for x in result}:
                    result.append({"name": car_name, "est_value": est_val})
            elif isinstance(entry, str):
                car_name = clean_car_name(entry)
                if car_name and car_name.lower() not in {x["name"].lower() for x in result}:
                    result.append({"name": car_name, "est_value": "цены нет"})

    if not result and fallback_name:
        cleaned = clean_car_name(fallback_name)
        if cleaned:
            result.append({"name": cleaned, "est_value": "цены нет"})

    return result


def normalize_series_reward_fields(parsed: dict) -> dict:
    """Нормализует награды серии и раскладывает их по series_rewards_80pts и series_rewards_160pts."""
    for key in ("series_rewards_80pts", "series_rewards_160pts"):
        if not isinstance(parsed.get(key), dict):
            parsed[key] = {"name": "", "est_value": "цены нет"}
        else:
            parsed[key]["name"] = clean_car_name(parsed[key].get("name", ""))
            parsed[key]["est_value"] = str(parsed[key].get("est_value") or "цены нет").strip() or "цены нет"

    r1 = parsed["series_rewards_80pts"]["name"]
    r2 = parsed["series_rewards_160pts"]["name"]
    raw_series = str(parsed.get("series_rewards") or "").strip()

    if raw_series and (not r1 or not r2):
        parts = [
            p.strip()
            for p in re.split(r"\s*(?:\band\b|,|/|\+|;)\s*", raw_series, flags=re.IGNORECASE)
            if p.strip()
        ]
        cleaned = [clean_car_name(p) for p in parts if clean_car_name(p)]

        if not r1 and len(cleaned) >= 1:
            parsed["series_rewards_80pts"]["name"] = cleaned[0]
            r1 = cleaned[0]
        if not r2 and len(cleaned) >= 2:
            parsed["series_rewards_160pts"]["name"] = cleaned[1]
            r2 = cleaned[1]

    if not raw_series:
        combined = [x for x in (r1, r2) if x]
        parsed["series_rewards"] = " and ".join(combined)

    parsed["cars_20pts"] = normalize_car_list(parsed.get("cars_20pts"))
    parsed["cars_40pts"] = normalize_car_list(parsed.get("cars_40pts"))
    parsed["trading_advice"] = str(parsed.get("trading_advice") or "").strip()

    return parsed


def step_2_parse_with_deepseek(ctx: dict, search_text: str) -> dict | None:
    """ЭТАП 2: Извлечение точных данных для текущей недели и сезона через DeepSeek."""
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
Target calendar state: Series {ctx["series_num"]}, Week {ctx["week_num"]}, Season: {ctx["season_name"]}.

You are a precision data extractor for Forza Horizon 6 festival playlists.
Using ONLY the search snippets below, extract data specifically matching Series {ctx["series_num"]} and season "{ctx["season_name"]}" (Week {ctx["week_num"]}).

Search Snippets:
{search_text}

Return a JSON object with this exact schema:
{{
  "current_season": "{ctx["season_name"]}",
  "series_number": "Series {ctx["series_num"]}",
  "series_rewards": "<two series reward cars joined cleanly, e.g. 'Car A and Car B', or empty string if absent>",
  "series_rewards_80pts": {{"name": "<first series reward car name, regardless of 60/80 pts threshold, else ''>", "est_value": "цены нет"}},
  "series_rewards_160pts": {{"name": "<second series reward car name, regardless of 120/160 pts threshold, else ''>", "est_value": "цены нет"}},
  "cars_20pts": [{{"name": "<car for lower seasonal points threshold in {ctx["season_name"]} (e.g. 15 or 20 pts)>", "est_value": "цены нет"}}],
  "cars_40pts": [{{"name": "<car for higher seasonal points threshold in {ctx["season_name"]} (e.g. 30 or 40 pts)>", "est_value": "цены нет"}}],
  "trading_advice": "<concise practical trading/sniping tip in Russian specifically referencing {ctx["season_name"]} of Series {ctx["series_num"]} and the extracted cars>"
}}

Strict Rules:
1. Output ONLY raw valid JSON. No markdown fences (```), no extra text.
2. Prioritize snippets that explicitly mention Series {ctx["series_num"]} and "{ctx["season_name"]}". Do NOT mix cars from other seasons or unrelated weeks if "{ctx["season_name"]}" rewards are explicitly stated.
3. Put only pure car names in "name" fields (no point counts like "15 PTS" or "60 PTS").
4. Keep "est_value" as "цены нет" unless an explicit credit price is given in the snippets.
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
            parsed["series_number"] = f"Series {ctx['series_num']}"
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
