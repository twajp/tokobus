"""Validate management data and generate JSON for the app."""
import argparse
import csv
import json
import re
from datetime import date
from pathlib import Path
from urllib.parse import urlparse

PERIODS = ("semester", "summer", "winter", "spring")
ROUTES = ("station-campus", "campus-station", "campus-frc", "frc-campus")
PATTERNS = ("weekday", "saturday", "sunday-holiday")
HEADERS = ("departureTime", "stopId", "wheelchairAccessible", "hasConnection", "notes")
STATION_ROUTES = ROUTES[:2]
STATION_STOPS = ("kotesashi-north", "kotesashi-south")
CAMPUS_STOPS = ("campus-main-gate", "campus-south-gate")
COMMENTS = re.compile(r'("(?:\\.|[^"\\])*")|//[^\r\n]*|/\*[\s\S]*?\*/')


def require(condition, message):
    if not condition:
        raise ValueError(message)


def unique_object(items):
    result = {}
    for key, value in items:
        require(key not in result, f"Duplicate JSON key: {key}")
        result[key] = value
    return result


def load_jsonc(path):
    text = path.read_text(encoding="utf-8")
    # Match complete strings first so URLs and escaped quotes are not interpreted as comments.
    text = COMMENTS.sub(lambda match: match.group(1) or " ", text)
    return json.loads(text, object_pairs_hook=unique_object)


def keys(value, required, optional=(), context="object"):
    require(isinstance(value, dict), f"{context}: expected object")
    require(set(required) <= value.keys() <= set(required) | set(optional),
            f"{context}: missing or unsupported fields")


def valid_date(value, context):
    require(isinstance(value, str) and re.fullmatch(r"\d{4}-\d{2}-\d{2}", value),
            f"{context}: expected YYYY-MM-DD")
    try:
        return date.fromisoformat(value)
    except ValueError as error:
        raise ValueError(f"{context}: invalid date {value}") from error


def valid_url(value, context, allow_empty=False):
    require(isinstance(value, str), f"{context}: expected URL string")
    if allow_empty and not value:
        return
    parsed = urlparse(value)
    require(parsed.scheme == "https" and bool(parsed.hostname), f"{context}: expected HTTPS URL")


def date_list(values, context):
    require(isinstance(values, list), f"{context}: expected date list")
    for value in values:
        valid_date(value, context)
    require(len(set(values)) == len(values), f"{context}: duplicate date")


def read_csv(path, route):
    departures = []
    station = route in STATION_ROUTES
    required = "wheelchairAccessible" if station else "hasConnection"
    excluded = "hasConnection" if station else "wheelchairAccessible"
    stops = STATION_STOPS if station else CAMPUS_STOPS
    with path.open(newline="", encoding="utf-8") as stream:
        reader = csv.DictReader(stream)
        require(tuple(reader.fieldnames or ()) == HEADERS, f"{path}: invalid CSV header")
        for row in reader:
            context = f"{path}:{reader.line_num}"
            require(None not in row and all(value is not None for value in row.values()),
                    f"{context}: incorrect number of columns")
            require(re.fullmatch(r"(?:[01]\d|2[0-3]):[0-5]\d", row["departureTime"]),
                    f"{context}: invalid departureTime")
            require(row["stopId"] in stops, f"{context}: invalid stopId for route")
            require(row[required] in ("true", "false"), f"{context}: {required} must be true or false")
            require(row[excluded] == "", f"{context}: {excluded} is not applicable")
            departures.append({
                "departureTime": row["departureTime"],
                "stopId": row["stopId"],
                required: row[required] == "true",
            })
    return departures


def read_timetables(data_dir):
    root = data_dir / "timetables"
    timetables = {}
    for path in sorted(root.rglob("*.csv")):
        parts = path.relative_to(root).with_suffix("").parts
        if len(parts) == 3 and parts[0] in PERIODS:
            _, route, pattern = parts
            require(pattern in (*PATTERNS, "special"), f"{path}: invalid pattern")
        elif len(parts) == 4 and parts[0] == "special":
            _, day, route, pattern = parts
            valid_date(day, str(path))
            require(pattern == "special", f"{path}: invalid special pattern")
        else:
            raise ValueError(f"{path}: invalid timetable path")
        require(route in ROUTES, f"{path}: invalid route")
        timetable_id = "/".join(parts)
        timetables[timetable_id] = {
            "routeId": route,
            "patternId": pattern,
            "departures": read_csv(path, route),
        }
    for period in PERIODS:
        for route in ROUTES:
            for pattern in PATTERNS:
                timetable_id = f"{period}/{route}/{pattern}"
                require(timetable_id in timetables, f"Missing timetable: {timetable_id} (use a header-only CSV for no service)")
    return timetables


def validate_calendar(calendar, timetables):
    keys(calendar, ("periods", "overrides"), context="calendar")
    keys(calendar["periods"], PERIODS, context="periods")
    for name, period in calendar["periods"].items():
        keys(period, ("startDate", "label", "pdfUrl", "patternLabels"), ("endDate",), name)
        start = valid_date(period["startDate"], name)
        if "endDate" in period:
            require(valid_date(period["endDate"], name) >= start, f"{name}: end before start")
        require(isinstance(period["label"], str) and bool(period["label"]), f"{name}: invalid label")
        valid_url(period["pdfUrl"], name)
        keys(period["patternLabels"], PATTERNS, ("special",), f"{name}: patternLabels")
        for label in period["patternLabels"].values():
            require(isinstance(label, str) and bool(label), f"{name}: invalid pattern label")
        for route in ROUTES:
            if f"{name}/{route}/special" in timetables:
                require("special" in period["patternLabels"], f"{name}: missing special label")
    starts = [period["startDate"] for period in calendar["periods"].values()]
    require(len(set(starts)) == len(starts), "Periods must have distinct start dates")
    overrides = calendar["overrides"]
    keys(overrides, ("publicHolidaysWithClasses", "universityHolidays", "noServiceDates", "specialSchedules"),
         context="overrides")
    for field in ("publicHolidaysWithClasses", "universityHolidays", "noServiceDates"):
        date_list(overrides[field], field)
    require(isinstance(overrides["specialSchedules"], list), "Expected specialSchedules list")
    assigned = set()
    for entry in overrides["specialSchedules"]:
        keys(entry, ("dates", "pdfUrl", "routes"), context="special schedule")
        date_list(entry["dates"], "special dates")
        require(bool(entry["dates"]), "Empty special dates")
        valid_url(entry["pdfUrl"], "special PDF")
        require(isinstance(entry["routes"], dict) and bool(entry["routes"]), "Special schedule must specify its routes")
        for route, rule in entry["routes"].items():
            require(route in ROUTES, f"Unknown special route: {route}")
            keys(rule, ("status",), ("timetableId",), f"special route {route}")
            status = rule["status"]
            require(status in ("scheduled", "noService", "pdfOnly", "unregistered"), f"Invalid special status: {status}")
            if status == "scheduled":
                timetable_id = rule.get("timetableId")
                require(isinstance(timetable_id, str) and timetable_id in timetables,
                        f"Missing timetable reference: {timetable_id}")
                table = timetables[timetable_id]
                require(table["routeId"] == route and bool(table["departures"]), f"Invalid reference: {timetable_id}")
            else:
                require("timetableId" not in rule, f"{status} cannot reference a timetable")
            for day in entry["dates"]:
                require((day, route) not in assigned, f"Conflicting special schedules: {day}/{route}")
                assigned.add((day, route))


def validate_notice(notice):
    keys(notice, ("id", "flag", "defaultCheckbox", "allowDoNotShowAgain", "title", "content", "url"),
         context="notice")
    require(type(notice["id"]) is int and notice["id"] >= 0, "Invalid notice id")
    for field in ("flag", "defaultCheckbox", "allowDoNotShowAgain"):
        require(type(notice[field]) is bool, f"{field}: expected boolean")
    for field in ("title", "content"):
        require(isinstance(notice[field], str), f"{field}: expected string")
        if notice["flag"]:
            require(bool(notice[field].strip()), f"{field}: required for an active notice")
    valid_url(notice["url"], "notice URL", allow_empty=True)


def build(data_dir, output_dir):
    calendar = load_jsonc(data_dir / "calendar.jsonc")
    notice = load_jsonc(data_dir / "notices.jsonc")
    timetables = read_timetables(data_dir)
    validate_calendar(calendar, timetables)
    validate_notice(notice)
    output_dir.mkdir(parents=True, exist_ok=True)
    documents = {
        "timetable.json": {"schemaVersion": 1, "calendar": calendar, "timetables": timetables},
        "notices.json": notice,
    }
    for name, document in documents.items():
        (output_dir / name).write_text(json.dumps(document, ensure_ascii=False, separators=(",", ":")) + "\n",
                                      encoding="utf-8")
    return len(timetables), sum(len(table["departures"]) for table in timetables.values())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data-dir", type=Path, default=Path("data"))
    parser.add_argument("--output-dir", type=Path, default=Path("build/data"))
    args = parser.parse_args()
    tables, departures = build(args.data_dir, args.output_dir)
    print(f"Generated {tables} timetables with {departures} departures")


if __name__ == "__main__":
    main()
