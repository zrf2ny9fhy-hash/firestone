"""CPU-only checks for game-by-game video evaluation using local synthetic JPEGs."""
import contextlib
import io
import json
import math
import tempfile
import unittest
from argparse import Namespace
from pathlib import Path

import torch
from PIL import Image

from models import ACTIONS
from train import predict
from video_shadow import fit


BUILD = "37.2.258741"


class VideoShadowTests(unittest.TestCase):
    def setUp(self):
        self.addCleanup(torch.set_num_threads, torch.get_num_threads())
        torch.set_num_threads(1)
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.manifest = self.root / "clips.jsonl"
        self.rows = []
        # Overlap within a game is normal: 01–03 and 02–04 share two JPEGs.
        for i, game in enumerate(("M01", "M02", "M03")):
            batch = f"{i+1:08d}-1111-4111-8111-111111111111"
            names = []
            for frame in range(1, 5):
                name = f"firestone-{batch}-{frame:02d}.jpg"
                Image.new("RGB", (320, 180), (60*i, 40*frame, 120)).save(self.root / name)
                names.append(name)
            for step in range(2):
                self.rows.append(dict(version=1, game=game, build=BUILD, reviewed=True,
                                      action=ACTIONS[2*i+step], frames=names[step:step+3]))

    def run_fit(self, folder, holdout=None):
        lines = (json.dumps(row, ensure_ascii=False) + "\n" for row in self.rows)
        self.manifest.write_text("".join(lines), encoding="utf8")
        return fit(self.manifest, self.root / folder, build=BUILD, source="synthetic",
                   holdout={"M03"} if holdout is None else holdout, seed=42, epochs=1, batch=4)

    def test_rounds_and_checkpoint(self):
        output = self.root / "run"
        report = self.run_fit("run")
        self.assertEqual(report["schema"], 1)
        self.assertEqual(report["source"], "synthetic")
        self.assertEqual(report["build"], BUILD)
        self.assertEqual(report["actions"], ACTIONS)
        self.assertEqual([r["learnedGames"] for r in report["rounds"]], [0, 1, 2])
        for i, r in enumerate(report["rounds"]):
            if i:
                self.assertEqual(r["beforeLearning"]["count"], 2)
            self.assertEqual(r["holdout"]["count"], 2)
            examples = r["examples"]
            self.assertCountEqual([e["actual"] for e in examples], ACTIONS[4:6])
            for example in examples:
                choices = example["choices"]
                self.assertEqual(len(choices), 3)
                self.assertEqual(len({name for name, _ in choices}), 3)
                for name, score in choices:
                    self.assertIn(name, ACTIONS)
                    self.assertTrue(math.isfinite(score))

        raw = (output / "report.json").read_text(encoding="utf8")
        self.assertEqual(json.loads(raw), report)
        html = (output / "review.html").read_text(encoding="utf8")
        self.assertTrue(html.strip())
        for path in (self.root, self.root.resolve()):
            self.assertNotIn(str(path), raw)
            self.assertNotIn(str(path), html)

        args = Namespace(model=output / "model.pt", input=self.manifest, device="cpu")
        stdout = io.StringIO()
        with contextlib.redirect_stdout(stdout):
            predict(args)
        predictions = [json.loads(line) for line in stdout.getvalue().splitlines()]
        self.assertEqual(len(predictions), 6)
        for row in predictions:
            self.assertEqual(list(row["probability"]), ACTIONS)
            self.assertAlmostEqual(sum(row["probability"].values()), 1, places=5)
        with self.assertRaises((ValueError, FileExistsError)):
            self.run_fit("run")
        self.assertEqual((output / "report.json").read_text(encoding="utf8"), raw)

    def test_holdout_answers_cannot_change_model_or_predictions(self):
        first = self.run_fit("first")
        self.rows[4]["action"], self.rows[5]["action"] = ACTIONS[8:10]
        second = self.run_fit("second")
        self.assertEqual(len(first["rounds"]), len(second["rounds"]))
        for a, b in zip(first["rounds"], second["rounds"]):
            left, right = a["examples"], b["examples"]
            self.assertCountEqual([e["actual"] for e in left], ACTIONS[4:6])
            self.assertCountEqual([e["actual"] for e in right], ACTIONS[8:10])
            self.assertEqual([e["choices"] for e in left], [e["choices"] for e in right])
            if a["learnedGames"]:
                self.assertEqual(a["beforeLearning"], b["beforeLearning"])

        def weights(folder):
            path = self.root / folder / "model.pt"
            return torch.load(path, map_location="cpu", weights_only=True)["weights"]

        old, new = weights("first"), weights("second")
        self.assertTrue(old)
        self.assertEqual(old.keys(), new.keys())
        for key in old:
            self.assertTrue(torch.equal(old[key], new[key]), key)

    def test_game_is_predicted_in_full_before_its_labels_are_learned(self):
        left = self.run_fit("original")
        self.rows[0]["action"] = ACTIONS[9]
        right = self.run_fit("changed")
        def first_game(result):
            return [x["choices"] for x in result["rounds"][1]["beforeExamples"]]
        self.assertEqual(first_game(left), first_game(right))
        self.assertNotEqual(left["rounds"][1]["examples"], right["rounds"][1]["examples"])

    def test_page_payload_does_not_embed_untrusted_html_or_paths(self):
        from video_shadow_report import render
        report = self.run_fit("page")
        report["rounds"][0]["examples"][0]["actual"] = "</script><i>unsafe</i>"
        report["folder"] = str(self.root)
        page = render(report)
        self.assertNotIn("</script><i>unsafe</i>", page)
        self.assertNotIn(str(self.root), page)
        self.assertIn("beforeExamples", page)

    def test_invalid_holdout(self):
        for i, excluded in enumerate((set(), {"M04"}, {"M03", "M04"}, {"M01", "M02", "M03"})):
            with self.subTest(holdout=excluded), self.assertRaises(ValueError):
                self.run_fit(f"split-{i}", excluded)

    def test_one_bad_row_must_not_be_silently_dropped(self):
        row = self.rows[0]
        bad_rows = {
            "mixed-build": dict(row, build="37.4.259999"),
            "unreviewed": dict(row, reviewed=False),
            "bad-name": dict(row, frames=["bad.jpg", *row["frames"][1:]]),
            "out-of-order": dict(row, frames=row["frames"][::-1]),
            "duplicate": self.rows[1],
        }
        for reason, bad in bad_rows.items():
            self.rows[0] = bad
            with self.subTest(reason=reason), self.assertRaises(ValueError):
                self.run_fit(reason)

    def test_copied_frame_across_games(self):
        source = self.root / self.rows[0]["frames"][0]
        holdout = self.root / self.rows[4]["frames"][0]
        holdout.write_bytes(source.read_bytes())
        with self.assertRaises(ValueError):
            self.run_fit("copied")


if __name__ == "__main__":
    unittest.main()
