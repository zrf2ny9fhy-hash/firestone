"""两种离线任务共享编码器结构，分别保存参数，不混用战斗和招募标签。"""
import torch
from torch import nn

OUTCOMES = ["胜", "平", "负"]
ACTIONS = ["购买", "出售", "打出", "刷新", "冻结", "解冻", "升级", "移位", "发现", "技能"]
FLAGS = ["shield", "taunt", "reborn", "venom", "poison", "windfury", "golden", "stealth"]
FRAMES = 3


class Encoder(nn.Module):
    def __init__(self, width, length, layers):
        super().__init__()
        self.position = nn.Parameter(torch.randn(1, length, width) * 0.02)
        block = nn.TransformerEncoderLayer(
            width, 4, width * 4, batch_first=True, activation="gelu", norm_first=True
        )
        self.layers = nn.TransformerEncoder(
            block, layers, norm=nn.LayerNorm(width), enable_nested_tensor=False
        )

    def forward(self, x, padding=None):
        return self.layers(x + self.position, src_key_padding_mask=padding)


class CombatValue(nn.Module):
    """全局状态 + 双方各一个英雄与七个站位，输出胜平负 logits。"""
    def __init__(self, vocab_size, width=128):
        super().__init__()
        self.cards = nn.Embedding(vocab_size, width, padding_idx=0)
        self.stats = nn.Sequential(nn.Linear(3 + len(FLAGS), width), nn.GELU(),
                                   nn.Linear(width, width))
        self.context = nn.Linear(2, width)
        self.encoder = Encoder(width, 17, 4)
        self.head = nn.Linear(width, len(OUTCOMES))

    def forward(self, ids, stats, context):
        pieces = self.cards(ids) + self.stats(stats)
        tokens = torch.cat([self.context(context).unsqueeze(1), pieces], dim=1)
        # 英雄位永不为 PAD。第一个全局 token 也必须参与注意力。
        mask = torch.cat([torch.zeros_like(ids[:, :1]), ids.eq(0).long()], dim=1).bool()
        return self.head(self.encoder(tokens, mask)[:, 0])


class VideoPolicy(nn.Module):
    """只看决策前的三帧，预测下一动作类型，不预测操作目标或坐标。"""
    def __init__(self, width=128):
        super().__init__()
        self.cnn = nn.Sequential(
            nn.Conv2d(3, 16, 5, 2, 2), nn.GELU(),
            nn.Conv2d(16, 32, 3, 2, 1), nn.GELU(),
            nn.Conv2d(32, 48, 3, 2, 1), nn.GELU(),
            nn.Conv2d(48, 64, 3, 2, 1), nn.GELU(),
            nn.AdaptiveAvgPool2d((3, 5)), nn.Flatten(), nn.Linear(64 * 15, width)
        )
        self.memory = nn.GRU(width, width, batch_first=True)
        self.encoder = Encoder(width, FRAMES, 2)
        self.head = nn.Linear(width, len(ACTIONS))

    def forward(self, images):
        batch, steps = images.shape[:2]
        features = self.cnn(images.flatten(0, 1)).reshape(batch, steps, -1)
        history, _ = self.memory(features)
        return self.head(self.encoder(history)[:, -1])
