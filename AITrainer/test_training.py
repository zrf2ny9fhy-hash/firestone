"""使用合成局面和纯色图片，验证 CPU 上的完整训练和推理流程。"""
import contextlib
import io
import json
import tempfile
import unittest
from argparse import Namespace
from pathlib import Path

import torch
from PIL import Image

from dataset import encode, prepare, read_rows, split_games, vocabulary
from train import LABELS, predict, train


def combat(game="A", turn=2):
    unit = dict(card="m1", attack=4, health=3, tier=1, shield=True)
    return dict(version=1, game=game, turn=turn, cap=15, heroes=["h1", "h2"],
                tiers=[2, 3], health=[25, 30], mine=[unit, dict(unit, card="m2")],
                theirs=[unit], engine="Firestone test", counts=[50, 5, 45])


class TrainingTests(unittest.TestCase):
    def setUp(self):
        torch.set_num_threads(1)
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.path = self.root / "clips.jsonl"

    def write(self, rows):
        self.path.write_text("".join(json.dumps(row) + "\n" for row in rows), encoding="utf8")

    def frames(self):
        for digit in "12":
            for n in range(1, 5):
                name = f"firestone-{digit * 36}-{n:02d}.jpg"
                Image.new("RGB", (320, 180), (int(digit)*60, n*10, 0)).save(self.root / name)
        self.assertEqual(prepare(self.root, self.path), 4)
        return read_rows(self.path, "video", training=False)

    def roundtrip(self, task, count):
        args = Namespace(task=task, seed=1, batch=2, epochs=1, device="cpu",
                         output=self.root / "model.pt", input=self.path)
        train(args)
        with self.assertRaises(ValueError):
            train(args)
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            predict(Namespace(model=args.output, input=self.path, device="cpu"))
        lines = out.getvalue().splitlines()
        self.assertEqual(len(lines), count)
        for line in lines:
            prob = json.loads(line)["probability"]
            self.assertEqual(list(prob), LABELS[task])
            self.assertAlmostEqual(sum(prob.values()), 1, places=5)

    def test_split_and_leakage(self):
        rows = [combat(g, t) for g in "ABCD" for t in (1, 2)]
        a, b = split_games(rows, 42)
        self.assertFalse({r["game"] for r in a} & {r["game"] for r in b})
        with self.assertRaises(ValueError):
            split_games(rows[:2], 42)
        vocab = vocabulary(a)
        row = b[0]
        changed = dict(row, counts=[1, 2, 97], damage=-8, placement=5)
        for before, after in zip(encode(row, vocab), encode(changed, vocab)):
            self.assertTrue(torch.equal(before, after))
        row["mine"][0]["card"] = "unknown"
        ids = encode(row, vocab)[0]
        self.assertEqual(ids[1].item(), 1)
        self.assertEqual(ids[3].item(), 0)
        row["mine"].reverse()
        self.assertEqual(encode(row, vocab)[0][2].item(), 1)

    def test_filter(self):
        self.write([combat(), combat(), dict(combat("B"), engine="Basic estimate"),
                    dict(combat("C"), counts=[0, 0, 1]), dict(combat("D"), mine=[])])
        self.assertEqual(len(read_rows(self.path, "combat")), 1)

    def test_combat(self):
        self.write([combat(g, t) for g in "AB" for t in (1, 2)])
        self.roundtrip("combat", 4)

    def test_video(self):
        rows = self.frames()
        with self.assertRaises(ValueError):
            read_rows(self.path, "video")
        for i, row in enumerate(rows):
            row.update(game=f"game-{i//2}", action=["购买", "升级"][i % 2], reviewed=True)
        self.write(rows)
        self.roundtrip("video", 4)

    def test_batch_is_not_game(self):
        rows = self.frames()
        self.write([dict(row, action="刷新", reviewed=True) for row in rows])
        with self.assertRaises(ValueError):
            read_rows(self.path, "video")

    def test_bad_sequence(self):
        rows = self.frames()
        rows[0]["frames"].reverse()
        rows[1]["frames"][0] = "../unrelated.jpg"
        rows[2]["frames"][0] = rows[0]["frames"][0]
        self.write([dict(row, game="one", action="购买", reviewed=True) for row in rows])
        self.assertEqual(len(read_rows(self.path, "video")), 1)


if __name__ == "__main__":
    unittest.main()
