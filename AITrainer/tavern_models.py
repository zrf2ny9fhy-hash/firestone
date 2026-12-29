"""Policies sharing the pinned TavernGym observation and action layouts."""
import torch
from torch import nn

SIZES = (8, 8, 7, 7, 16, 80, 70, 49)


class SeatPolicy(nn.Module):
    """A pooled table encoder and shared, position-aware slot heads."""
    def __init__(self, layout, vocab):
        super().__init__()
        self.layout = layout
        self.header = layout["GLOBAL_F"] + layout["N_QUESTS"]*layout["QUEST_F"] + layout["PENDING_KINDS"]
        self.first_card = 3 + layout["N_POWERS"] + 3*layout["N_QUESTS"] + layout["N_SECRETS"]
        self.embedding = nn.Embedding(vocab+1, 6, padding_idx=0)
        self.unit = nn.Linear(layout["MINION_F"]+6, 24)
        self.item = nn.Linear(layout["ITEM_F"]+6, 24)
        # Global facts, four pooled friendly/offer groups, prior opponent boards,
        # public opponent summaries, hero embedding and legal group counts.
        self.trunk = nn.Sequential(nn.Linear(self.header+5*24+layout["N_OPP"]*layout["OPP_F"]+6+8, 96),
                                   nn.Tanh(), nn.Linear(96, 64), nn.Tanh())
        self.base = nn.Linear(64, 15)
        self.slots = nn.ModuleList(nn.Sequential(nn.Linear(64+24+1, 24), nn.Tanh(), nn.Linear(24, n))
                                   for n in (1, 1, 1, 1, 8, 7, 7))
        self.value = nn.Linear(64, 1)
        self.discovery = None

    def forward(self, x, ids, mask):
        if not mask.any(-1).all():
            raise ValueError("empty legal action set")
        x = x.clamp(-10, 10)
        embedded = self.embedding(ids)
        f, c = self.header, self.first_card
        pools, slots = [], []
        for n, layer, width in [(7, self.unit, self.layout["MINION_F"])] + [
                (n, self.item, self.layout["ITEM_F"]) for n in (10, 8, 16)]:
            group = x[:, f:f+n*width].reshape(len(x), n, width)
            t = torch.tanh(layer(torch.cat((group, embedded[:, c:c+n]), -1))) * group[:, :, :1]
            pools.append(t.sum(1)/n)
            pos = torch.linspace(0, 1, n, device=x.device).expand(len(x), n)[:, :, None]
            slots.append(torch.cat((t, pos), -1))
            f, c = f+n*width, c+n
        opp_end = f + self.layout["OPP_F"]*self.layout["N_OPP"]
        prior = x[:, opp_end:].reshape(len(x), 49, self.layout["MINION_F"])
        memory = torch.tanh(self.unit(torch.cat((prior, embedded[:, -49:]), -1))) * prior[:, :, :1]
        counts = torch.stack([part.float().mean(1) for part in mask.split(SIZES, dim=1)], 1)
        z = self.trunk(torch.cat([x[:, :self.header], *pools, memory.mean(1), x[:, f:opp_end],
                                  embedded[:, 0], counts], 1))
        base = self.base(z)
        board, hand, shop, choice = slots
        scores = [base[:, :8]]
        for j, group in enumerate((shop, board, board, choice, hand, hand, board)):
            ctx = z[:, None].expand(-1, group.shape[1], -1)
            features = torch.cat((group, ctx), -1)
            logits = self.slots[j](features).flatten(1)
            if j == 3 and self.discovery is not None:
                # Only the Discover pending kind uses this optional specialist.
                logits = torch.where(x[:, 61:62].bool(), self.discovery(features).flatten(1), logits)
            scores.append(logits + base[:, 8+j:9+j])
        logits = torch.cat(scores, dim=1).masked_fill(~mask, -torch.inf)
        return logits, self.value(z).squeeze(1).tanh()


class EntityPolicy(nn.Module):
    """49 tokens: global, board, hand, shop, pending choices, public opponents."""
    def __init__(self, layout, vocab, depth, heads, width=64):
        super().__init__()
        if depth < 1 or heads < 1 or width % heads:
            raise ValueError("invalid attention configuration")
        self.layout = layout
        self.ids = nn.Embedding(vocab+1, 16, padding_idx=0)
        self.global_token = nn.Linear(68+16*2, width)
        self.unit = nn.Linear(31+16, width)
        self.item = nn.Linear(40+16, width)
        self.opponent = nn.Linear(9+16+width, width)
        self.slot = nn.Parameter(torch.randn(1, 49, width)*.02)
        self.layers = nn.ModuleList(
            nn.TransformerEncoderLayer(width, heads, width*2, dropout=0., batch_first=True,
                                       activation="gelu", norm_first=True)
            for _ in range(depth))
        self.norm = nn.LayerNorm(width)
        self.base = nn.Linear(width, 15)
        self.heads = nn.ModuleList(nn.Linear(width, n) for n in (1, 1, 1, 1, 8, 7, 7))
        self.value = nn.Linear(width, 1)

    def forward(self, x, ids, mask):
        if not mask.any(-1).all():
            raise ValueError("empty legal action set")
        b = len(x)
        x = torch.sign(x)*torch.log1p(x.abs())
        emb = self.ids(ids)
        # obs.rs puts the hero, powers, quests and secrets before all board cards.
        # Trinkets come after choices. Opponent heroes precede all last-seen boards.
        meta = torch.cat((emb[:, 1:19], emb[:, 60:68]), 1).mean(1)
        global_token = self.global_token(torch.cat((x[:, :68], emb[:, 0], meta), -1))
        board = x[:, 68:285].reshape(b, 7, 31)
        items = x[:, 285:1645].reshape(b, 34, 40)
        public = x[:, 1645:1708].reshape(b, 7, 9)
        prior = x[:, 1708:].reshape(b, 49, 31)
        memory = self.unit(torch.cat((prior, emb[:, 75:]), -1))
        memory = memory.masked_fill(prior[:, :, :1] == 0, 0.).reshape(b, 7, 7, -1).mean(2)
        tokens = torch.cat((global_token[:, None],
                            self.unit(torch.cat((board, emb[:, 19:26]), -1)),
                            self.item(torch.cat((items, emb[:, 26:60]), -1)),
                            self.opponent(torch.cat((public, emb[:, 68:75], memory), -1))), 1)
        padding = torch.cat((torch.zeros_like(ids[:, :1], dtype=torch.bool),
                             board[:, :, 0] == 0, items[:, :, 0] == 0, public[:, :, 0] == 0), 1)
        tokens = tokens + self.slot
        for layer in self.layers:
            tokens = layer(tokens, src_key_padding_mask=padding)
        z, board, hand, shop, choice, _ = self.norm(tokens).split((1, 7, 10, 8, 16, 7), 1)
        base = self.base(z[:, 0])
        parts = [base[:, :8]]
        for j, group in enumerate((shop, board, board, choice, hand, hand, board)):
            parts.append(self.heads[j](group).flatten(1) + base[:, 8+j:9+j])
        return torch.cat(parts, 1).masked_fill(~mask, -torch.inf), self.value(z[:, 0]).squeeze(1).tanh()
