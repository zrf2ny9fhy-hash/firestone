import unittest

from archive_power import candidates, keep, CREATE, MODE, VERSION


class ArchiveTest(unittest.TestCase):
    def setUp(self):
        self.prefix = "D 10:11:12.1234567 "
        self.lines = [self.prefix+x for x in (CREATE, MODE+"GT_BATTLEGROUNDS", VERSION+"258741")]

    def test_only_power_with_verified_build(self):
        found = {}
        records = [dict(recorded=4, source="decks", lines=self.lines),
                   dict(recorded=7, source="power", lines=self.lines)]
        segments = list(candidates(records))
        self.assertEqual(segments, [(7, self.lines)])
        keep(found, *segments[0], "256589")
        self.assertFalse(found)
        keep(found, *segments[0], "258741")
        self.assertEqual(len(found), 1)

    def test_reject_mixed_modes_and_repeated_snapshots(self):
        found = {}
        keep(found, 1, self.lines + [self.prefix+MODE+"GT_BATTLEGROUNDS_DUO"], "258741")
        keep(found, 1, self.lines + [self.prefix+VERSION+"1"], "258741")
        self.assertFalse(found)
        keep(found, 2, self.lines, "258741")
        keep(found, 3, self.lines + ["additional event"], "258741")
        keep(found, 4, self.lines, "258741")
        self.assertEqual(list(found.values()), [(3, self.lines+["additional event"])])

    def test_new_game_resets_mode_and_build(self):
        records = [dict(recorded=1, source="power", lines=self.lines+[self.prefix+CREATE])]
        found = {}
        for stamp, lines in candidates(records):
            keep(found, stamp, lines, "258741")
        self.assertEqual(len(found), 1)
        self.assertEqual(list(found.values())[0][1], self.lines)
