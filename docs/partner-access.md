# HSGuru、Vicious Syndicate 和 Hearthstone-Decks 接入清单

2026-12-28 已通过 [HSGuru 项目 Issue #217](https://github.com/borisbabic/d0nkey.top/issues/217) 申请套牌读取、对局贡献和收藏同步权限。请沿用该讨论，避免重复申请。发布时三家均未向本项目确认写入权限。下列结果只表示公开读取测试的结果，没有调用投稿写入或上传玩家数据。原版 Firestone、HDT 及其他追踪器的合作关系不代表本项目拥有同样的访问权。

## 只读实测与接入边界

| 站点 | 公开入口和结果 | 本版做法 |
| --- | --- | --- |
| HSGuru | [关于与联系方式](https://www.hsguru.com/about)、[套牌](https://www.hsguru.com/decks)、[主播说明](https://www.hsguru.com/streamer-instructions)、[套牌查看器](https://www.hsguru.com/deckviewer) 和 [聊天机器人说明](https://api.hsguru.com/chat-bot-command-hook/help) 在本次客户端测试中均返回 403 | 只提供浏览器入口、本地文件提取及手动复制。未验证真人浏览器登录后的行为。保留访问限制，未尝试通过镜像或会话凭据读取。 |
| vS | [RSS](https://www.vicioussyndicate.com/feed/) 200，10 条。公开文章 JSON 请求也返回 200。抽查一份 [套牌库](https://www.vicioussyndicate.com/deck-library/) 页面，本地读取出 30 张标准萨满套牌 | 沿用用户点击的 RSS 阅读和原文链接。依据 [使用条款](https://www.vicioussyndicate.com/terms-of-service/) 中的自动访问限制，未接入文章 JSON 或站点自动采集。扩展读取与数据贡献均需先确认许可。 |
| Hearthstone-Decks | [公开文章 JSON](https://hearthstone-decks.net/wp-json/wp/v2/posts?per_page=36&_fields=link,date_gmt,title,content) 200，36 篇中 35 套通过校验。[RSS](https://hearthstone-decks.net/feed/) 200，36 条中 3 条有可解析的代码 | 用户点击时只请求一页，正文仅用于本机提取代码。接口不可用或整页无有效套牌时回退 RSS。打开 [投稿页](https://hearthstone-decks.net/submit/) 会跳转到官方 Google 表单，实测 200。没有通过程序填写或提交。 |

HTML 与 TXT 文件仅在用户选择后于本机读取，最大 4 MB、UTF-8 编码，最多提取 60 段不同的有效代码。仅含动态脚本、图片或短链接的页面可能提取不到代码。若网站能复制套牌码，可直接粘贴。HSGuru 原站未通过在线读取验证，本机文件解析使用合成样本和公开 vS 页面验证。

## 各站申请

在「设置 → 整合 → 第三方 → 合作授权」选择网站，检查英文草稿，复制后在官方渠道联系。发送前补充维护者署名、联系邮箱、预计用户量和请求频率，确认项目网址可供对方访问。请勿附带真实战网 ID、玩家对局、日志、会话凭据或密钥。

| 优先级 | 联系方式 | 需要对方明确的事项 |
| --- | --- | --- |
| 1 · HSGuru | [D0nkey 的联系页](https://www.hsguru.com/about)，可选 Discord 或 GitHub Issue | 是否提供获准的套牌列表和查看接口，账号如何关联、撤销，回放默认可见性、收藏增量同步、重试去重与删除。请求独立应用身份、测试账号及样例。 |
| 2 · vS | [联系表单](https://www.vicioussyndicate.com/contact-us/)，注明 Data Reaper。[数据贡献说明](https://www.vicioussyndicate.com/data-collection/) | 先确认阅读器和套牌使用范围，再询问独立客户端提交渠道、可接受模式、必要的排名粒度、双方卡牌、去重规则、缺失数据处理及用户退出流程。本地出牌样本为自定义格式。 |
| 3 · Hearthstone-Decks | [合作页](https://hearthstone-decks.net/partner-with-us/) 公布的 neon31HS@gmail.com，Discord 用户 neon31 | 确认公开内容引用、缓存和署名条件。询问能否用接口投稿、代码与排名字段、战绩证明、作者确认、发布许可、审核结果和撤回机制。 |

三封草稿均要求确认应用注册、测试环境、调用额度及数据可用范围。联系人回信后先用虚构数据验证接口、重复提交和撤销，获得玩家对具体平台及数据类别的明确同意后再开放直传。若需服务端凭据，应保留在受控服务端，不能打入客户端或提交到仓库。

## 投稿与隐私

Hearthstone-Decks 当前投稿表单要求常规天梯套牌达到传说前 500、至少 10 场，作者自行确认并同意网站发布。理论构筑等特殊类别请以官网为准。客户端仅按同一代码最近 30 天的标准或狂野天梯胜负预检，30 天为本机统计选择。只取赛后识别值，可能识别错误，复制前需自行核验。复制内容包括模式、职业、最佳传说排名、胜负场数和套牌码。

本机的出牌样本最多 50 场，只包含模式、双方职业、胜负与已打出卡牌的次数。没有加入姓名、账号、时间、手牌、原始日志、回放或外部统计。罕见的对局组合仍有被识别的可能，建议仅在本机查看。申请合作无需发送样本。
