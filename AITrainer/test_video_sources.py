"""Offline checks for source permissions, game isolation and challenge-only highlights."""
import json
import tempfile
import unittest
from pathlib import Path

import torch
from PIL import Image

from models import ACTIONS
from video_shadow import fit
from video_sources import prepare, partition_sources, room_hints

BUILD = "37.2.258741"


class VideoSourceTests(unittest.TestCase):
    def setUp(self):
        self.addCleanup(torch.set_num_threads, torch.get_num_threads())
        torch.set_num_threads(1)
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.rows, self.records = [], []
        for i, kind in enumerate(("personal", "tournament", "stream", "tournament"), 1):
            game = f"M{i:02d}"
            self.records.append(dict(game=game, kind=kind, build=BUILD, mode="bg-solo",
                                     permission="train" if i < 3 else "evaluate",
                                     scope="highlight" if i == 4 else "full",
                                     perspective="player", continuous=True,
                                     match=f"L{i:02d}", origin=f"S{i:02d}"))
            batch = f"{i:08d}-1111-4111-8111-111111111111"
            frames = []
            # Two challenge clips and one ordinary holdout clip make swaps visible.
            for n in range(1, 5 if i == 4 else 4):
                name = f"firestone-{batch}-{n:02d}.jpg"
                Image.new("RGB", (320, 180), (45*i, 40*n, 110)).save(self.root / name)
                frames.append(name)
                if n >= 3:
                    self.rows.append(dict(version=1, game=game, build=BUILD, reviewed=True,
                                          action=ACTIONS[len(self.rows)], frames=frames[-3:]))

    def run_fit(self, folder, records=None, *, no_sources=False):
        manifest = self.root / "clips.jsonl"
        manifest.write_text("".join(json.dumps(row) + "\n" for row in self.rows), encoding="utf8")
        options = {}
        if not no_sources:
            sources = self.root / "sources.json"
            sources.write_text(json.dumps(self.records if records is None else records), encoding="utf8")
            options["sources"] = sources
        return fit(manifest, self.root / folder, build=BUILD, holdout={"M03"},
                   source="reviewed", seed=42, epochs=1, batch=4, **options)

    def reject_change(self, name, index, **changes):
        records = self.records.copy()
        records[index] = dict(records[index], **changes)
        with self.subTest(case=name), self.assertRaises(ValueError):
            self.run_fit(name, records)

    def test_separate_full_games_and_highlights(self):
        for direction, kinds in enumerate((("tournament", "stream"), ("stream", "tournament"))):
            self.records[1]["kind"], self.records[2]["kind"] = kinds
            self.records[3]["kind"] = kinds[0]
            report = self.run_fit(f"mixed-{direction}")
            rounds = report["rounds"]
            self.assertEqual([r["learnedGames"] for r in rounds], [0, 1, 2])
            self.assertEqual([r["learnedClips"] for r in rounds], [0, 1, 2])
            for r in rounds:
                self.assertEqual(r["holdout"]["count"], 1)
                self.assertEqual(r["challenge"]["count"], 2)
                self.assertEqual([x["actual"] for x in r["examples"]], [ACTIONS[2]])

    def test_highlight_answers_cannot_change_weights(self):
        # Even with training permission, highlights must remain a separate challenge.
        self.records[3]["permission"] = "train"
        first = self.run_fit("first")
        self.rows[3]["action"], self.rows[4]["action"] = ACTIONS[8:10]
        second = self.run_fit("second")
        self.assertEqual(first["rounds"][-1]["learnedGames"], 2)
        self.assertEqual([r["examples"] for r in first["rounds"]],
                         [r["examples"] for r in second["rounds"]])

        def weights(folder):
            return torch.load(self.root / folder / "model.pt", map_location="cpu", weights_only=True)["weights"]

        a, b = weights("first"), weights("second")
        self.assertTrue(a)
        self.assertEqual(a.keys(), b.keys())
        for key in a:
            self.assertTrue(torch.equal(a[key], b[key]), key)

    def test_exactly_one_source_per_reviewed_game(self):
        with self.assertRaises(ValueError):
            self.run_fit("missing-file", no_sources=True)
        with self.assertRaises(ValueError):
            self.run_fit("missing-game", self.records[:-1])
        with self.assertRaises(ValueError):
            self.run_fit("duplicate-game", self.records + [self.records[0]])

    def test_match_and_origin_leakage(self):
        self.reject_change("same-match-in-training", 1, match="L01")
        self.reject_change("same-match-across-splits", 2, match="L02")
        self.reject_change("train-holdout", 2, origin="S02")
        self.reject_change("train-challenge", 3, origin="S02")
        self.reject_change("holdout-challenge", 3, origin="S03")

    def tagged(self):
        for row, code in zip(self.rows, ("S01", "E01", "S05", "S11", "S11"), strict=True):
            row["sourceCode"] = code
        for record, code in zip(self.records, ("S01", "E01", "S05", "S11"), strict=True):
            record.update(sourceCode=code, kind="tournament" if code == "E01" else "stream",
                          player="guest" if code == "E01" else code, origin=code)

    def test_directory_groups_are_hints_only_and_no_private_ids_in_report(self):
        self.tagged()
        report = self.run_fit("tagged")
        self.assertEqual(report["directoryRooms"], {"learn": 2, "holdout": 1, "challenge": 1})
        for name in ("report.json", "review.html"):
            result = (self.root / "tagged" / name).read_text()
            for private in ('"S05"', '"guest"', '"E01"'):
                self.assertNotIn(private, result)
        output = self.root / "pending.json"
        prepare(self.root / "clips.jsonl", output)
        draft = json.loads(output.read_text())
        self.assertEqual([r["kind"] for r in draft], ["stream", "tournament", "stream", "stream"])
        self.assertEqual([r["player"] for r in draft], ["S01", "", "S05", "S11"])
        self.assertTrue(all(r["permission"] == "pending" and not r["continuous"] for r in draft))
        with self.assertRaises(ValueError):
            fit(self.root / "clips.jsonl", self.root / "override", build=BUILD,
                holdout={"M03"}, source="synthetic")

    def test_room_and_player_cannot_leak_even_under_another_origin(self):
        self.tagged()
        self.reject_change("missing-code", 2, sourceCode="")
        self.reject_change("room-swap", 2, sourceCode="S06")
        self.reject_change("missing-player", 1, player="")
        self.reject_change("event-as-stream", 1, kind="stream")
        self.reject_change("other-channel", 1, player="s05")
        self.reject_change("other-player", 1, player="S11")
        self.rows[2]["sourceCode"] = "S01"
        self.reject_change("repeat-room", 2, sourceCode="S01", player="guest2", origin="other")
        self.rows[-1]["sourceCode"] = "S10"
        with self.assertRaisesRegex(ValueError, "多个房间"):
            room_hints(self.rows)

    def test_all_directory_codes_and_invalid_inputs(self):
        for code in [f"S{i:02}" for i in range(1,14)] + ["E01"]:
            self.assertEqual(room_hints([dict(game="G", sourceCode=code)]), {"G":code})
        for code in ("S00", "S14", "E02", "", None, "https://example.org", ["S01"]):
            with self.assertRaises(ValueError):
                room_hints([dict(game="G", sourceCode=code)])

    def test_source_permission(self):
        self.reject_change("evaluate-only", 1, permission="evaluate")
        self.reject_change("no-permission", 0, permission="unknown")
        for index in (1, 2, 3):
            self.reject_change(f"firestone-{index}", index, kind="firestone")
        self.reject_change("highlight-in-holdout", 2, scope="highlight")
        self.reject_change("unknown-source", 2, kind="unknown")

    def test_pending_template_and_private_report(self):
        self.records[1].update(origin="private_event", match="private_lobby")
        report = self.run_fit("private")
        self.assertEqual(report["gameKinds"]["2"], "tournament")
        for name in ("report.json", "review.html"):
            text = (self.root / "private" / name).read_text(encoding="utf8")
            self.assertNotIn("private_lobby", text)
            self.assertNotIn("private_event", text)
            self.assertIn("challengeExamples", text)
        pending = self.root / "draft.json"
        self.assertEqual(prepare(self.root / "clips.jsonl", pending), 4)
        self.assertTrue(all(r["permission"] == "pending" for r in json.loads(pending.read_text())))
        with self.assertRaises(FileExistsError):
            prepare(self.root / "clips.jsonl", pending)
        with self.assertRaises(ValueError):
            partition_sources(pending, BUILD, {"M03"})

    def test_duplicate_metadata_and_no_learning_games(self):
        path = self.root / "draft.json"
        path.write_text(json.dumps(self.records).replace('"kind":', '"kind":"firestone","kind":', 1))
        with self.assertRaisesRegex(ValueError, "重复字段"):
            partition_sources(path, BUILD, {"M03"})
        for r in self.records[:2]:
            r["scope"] = "highlight"
        with self.assertRaisesRegex(ValueError, "至少需要"):
            self.run_fit("no-training")

    def test_build_mode_and_viewpoint(self):
        self.reject_change("wrong-build", 2, build="37.4.259999")
        self.reject_change("wrong-mode", 1, mode="bg-duos")
        self.reject_change("non-player", 3, perspective="spectator")
        self.reject_change("camera-cut", 1, continuous=False)


if __name__ == "__main__":
    unittest.main()
