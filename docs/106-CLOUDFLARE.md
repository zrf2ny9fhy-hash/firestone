# Firestone 0.9.16 · Cloudflare 云端战绩

基于 v0.9.15，macOS Apple Silicon，构建号 222。每位用户连接自己的 Worker 和 D1。安装包不包含服务器地址或访问令牌。现有的第三方英雄统计与此功能独立。

## 在客户端使用

打开 macOS 菜单栏「Cloudflare → 云端战绩」，或在战棋设置点「云端战绩」。

- 已配置的客户端启动后检查一次，运行期间每五分钟同步。关闭自动同步后仍能点「立即同步」。离线时本机继续记录，恢复网络后下次同步会重试。
- 「读取云端」只取列表，支持按模式、英雄、结果或套牌搜索。「回放」会读取对应战棋快照。「导出」将选中的原始记录保存为 JSON。读取、回放和导出均不会覆盖本机数据库。
- 在另一台 Mac 上使用「连接设置」输入自有 Worker 的 HTTPS 根地址和客户端同步令牌。保存前先验证。令牌存放在本机钥匙串。只向信任的服务授权，连接后可关闭自动同步。
- 这是战绩同步。删除本机数据不会删除云端记录，云端列表也不会自动合并进本地数据库。遇到版本冲突可读取并导出云端版本，原记录保留。

## 记录范围

| 模式 | 读取来源 | 处理 |
| --- | --- | --- |
| 酒馆战棋 | battlegrounds.sqlite 的 bg_games | 有名次或已确认投降的结算，排除被合并的断线片段。包括已有的名次、分数、阵容及回合。 |
| 构筑 | tracker_stats.sqlite 的 constructed_games | 实际保存的对局与所用套牌，去掉对手显示名。跳过仅来自旧汇总表的记录。 |
| 竞技场 | arena.sqlite 的 arena_book | 按轮次同步至少有一场比赛的记录，有新比赛时更新。 |

不同于完整目录备份，此通道不打包原始日志、账号凭据、截图、识别日志、全量套牌目录、公共缓存或应用配置。统计值以本机已有记录为准。个人记录可能包含套牌名、对战事件和阵容，持有同步令牌的人可读写该服务的战绩。客户端不上传其他账号的服务凭据。请单独保管同步令牌。

## 部署到自己的服务

在 [cloudflare](../cloudflare) 目录安装依赖。使用项目 Wrangler 运行。创建 D1 后将 wrangler.example.toml 复制为 wrangler.toml，填写自己的 Worker 名、数据库名称和 ID。以下示例使用 firestone-data。已有自己的服务时，先确认账号和资源再执行迁移。

```sh
pnpm install
pnpm test
pnpm exec wrangler whoami
pnpm exec wrangler d1 execute firestone-data --remote --file=migrations/0001_init.sql
pnpm exec wrangler d1 execute firestone-data --remote --file=migrations/0002_records.sql
pnpm exec wrangler deploy --dry-run
pnpm exec wrangler deploy --keep-vars
pnpm exec wrangler secret put SYNC_TOKEN
```

仅在 Wrangler 的凭据提示中输入随机生成的同步令牌，至少 32 个字符。若需要旧文件及条目接口，另设不同的 API_TOKEN。未设置时这些接口拒绝请求。保持预览 URL 关闭。此前公开读取的旧客户端需要改为携带授权。旧备份原样保留。数据库与请求用量以自己的 Cloudflare 账户为准。

## 调用接口

所有战绩请求均使用 HTTPS 和 Authorization 请求头，值为 Bearer 加空格及同步令牌。没有公开读取通道。客户端禁止跟随重定向。

| 请求 | 返回 |
| --- | --- |
| GET /api/v1/records | 按 id 排序的 items 元数据，最多 200 条。next 非空时使用 ?after=next 的实际值读取下一页。 |
| GET /api/v1/records/{id} | 单条完整记录。payload 为 JSON 字符串，digest 为对应 UTF-8 字节的 SHA-256。 |
| POST /api/v1/records | JSON 数组，每批最多 20 条。返回 changed 数量。 |

kind 为 bg、constructed 或 arena。id 为 kind、英文冒号和原始记录 id 拼接后计算的 SHA-256。played 为 Unix 秒，label 和 detail 用于列表。payload 内日期沿用 Swift Codable 的参考时间。更新时携带上次确认过的摘要 base。服务端按主键及旧摘要写入，客户端再次拉取列表核对，避免重复写入和静默覆盖。单条 payload 上限为 1,800,000 字节。

## 验证

使用 Node 24 运行 cloudflare/tests/records.mjs，覆盖权限隔离、非法批次、重复请求、并发旧版本、按需读取和跨页数据。客户端参数 --cloud-check 仅统计本机记录，显式加 --cloud-upload 后才使用已配置的连接执行同步并抽查三类结果。正式安装前核对签名和发布包摘要。
