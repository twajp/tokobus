import copy
import json
import tempfile
import unittest
from pathlib import Path

from build_timetable_data import (
    build, load_jsonc, read_csv, read_timetables, validate_calendar, validate_notice,
)

DATA = Path(__file__).resolve().parents[1] / "data"
HEADER = "departureTime,stopId,wheelchairAccessible,hasConnection,notes\n"


class DataTests(unittest.TestCase):
    def test_complete_dataset_generates_valid_json(self):
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory)
            tables, departures = build(DATA, target)
            result = json.loads((target / "timetable.json").read_text(encoding="utf-8"))
            self.assertEqual(result["schemaVersion"], 1)
            self.assertEqual(tables, len(result["timetables"]))
            self.assertGreater(departures, 0)
            self.assertEqual(json.loads((target / "notices.json").read_text(encoding="utf-8")),
                             load_jsonc(DATA / "notices.jsonc"))

    def test_csv_preserves_false_and_omits_irrelevant_properties(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "table.csv"
            path.write_text(HEADER + "07:45,kotesashi-north,false,,note\n", encoding="utf-8")
            self.assertEqual(read_csv(path, "station-campus"), [
                {"departureTime": "07:45", "stopId": "kotesashi-north", "wheelchairAccessible": False}
            ])
            path.write_text(HEADER + "08:25,campus-main-gate,,true,\n", encoding="utf-8")
            self.assertEqual(read_csv(path, "campus-frc"), [
                {"departureTime": "08:25", "stopId": "campus-main-gate", "hasConnection": True}
            ])
            path.write_text(HEADER, encoding="utf-8")
            self.assertEqual(read_csv(path, "campus-frc"), [])

    def test_rejects_invalid_csv(self):
        cases = [
            "24:00,kotesashi-north,false,,\n",
            "07:45,kotesashi-north,,,\n",
            "07:45,kotesashi-north,false,true,\n",
            "07:45,campus-main-gate,false,,\n",
            "07:45,kotesashi-north,no,,\n",
        ]
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "table.csv"
            for row in cases:
                with self.subTest(row=row), self.assertRaises(ValueError):
                    path.write_text(HEADER + row, encoding="utf-8")
                    read_csv(path, "station-campus")

    def test_jsonc_preserves_urls_and_strings(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "test.jsonc"
            path.write_text('// comment\n{"url":"https://example.com", /* comment */ "value":"//x"}',
                            encoding="utf-8")
            self.assertEqual(load_jsonc(path), {"url": "https://example.com", "value": "//x"})

    def test_rejects_missing_references_and_invalid_dates(self):
        calendar = load_jsonc(DATA / "calendar.jsonc")
        tables = read_timetables(DATA)
        invalid = copy.deepcopy(calendar)
        invalid["overrides"]["specialSchedules"].append({
            "dates": ["2099-01-01"], "pdfUrl": "https://example.com/a.pdf",
            "routes": {"station-campus": {"status": "scheduled", "timetableId": "missing"}},
        })
        with self.assertRaises(ValueError):
            validate_calendar(invalid, tables)
        invalid = copy.deepcopy(calendar)
        invalid["periods"]["winter"]["startDate"] = "2026-02-30"
        with self.assertRaises(ValueError):
            validate_calendar(invalid, tables)

    def test_notice_requires_boolean_flag(self):
        notice = load_jsonc(DATA / "notices.jsonc")
        notice["flag"] = "false"
        with self.assertRaises(ValueError):
            validate_notice(notice)


if __name__ == "__main__":
    unittest.main()
