# 国内服务器迁移准备

当前发行包继续使用原有战绩服务，不自动迁移数据。此目录供测试部署。Node.js 24 单进程使用内置 SQLite，通过适配层复用原有请求校验和按账号隔离逻辑。部署时携带仓库内 cloudflare 目录的源码及 SQL，无需 Cloudflare 凭据。

1. 在空白目录测试 node regional/test.mjs。设置 FIRESTONE_DATA 为仓库外仅服务用户可读写的专用绝对路径，再运行 node regional/server.mjs。默认只监听本机 8787。不要将数据目录或报表加入版本库。
2. 正式对外前配置 HTTPS 和备案所需手续。反向代理必须重写 X-Real-IP，限制请求大小，开启速率限制，关闭含凭据的日志。仅让代理访问进程。服务启动后 accounts.sqlite 和 community.sqlite 各自初始化，视频写入私有 videos 子目录。生产前还需数据库备份、磁盘总量告警、注册码防滥用、过期和失败分片清理、压力测试。
3. 将 FirestoneBackendOrigin 填入签名前的 Info.plist，值为不带尾斜线和路径的 HTTPS 域名。仅切换测试包，测试注册、不同账号同 ID 隔离、同步、断网补传、删除和账号迁移。主机更换后需重新登录，贡献凭据及同意开关按服务主机隔离。正式切换前单独确认迁移范围、停写窗口和回滚，保留账号 ID、登录码摘要和记录摘要，作废旧会话。没有执行生产数据导入。
4. 可在测试包显式配置布尔值 FirestoneVideoEnabled。私有 MP4 上传按 4 MiB 分片，从服务端偏移量续传。每账号 5 GB 试验额度，每文件上限 2 GB。只处理开启后新录制的视频。视频训练另行选择，保存在 movies 表的 training 字段，撤回会清除该标记。开发者仅可使用 training=1 且 bytes=size 的视频。删除账号清除其视频。此版本服务端为本地磁盘原型，不包含 COS、云视频点播或训练流水线。大规模开放前改用私有对象存储并增加生命周期与授权检查。
5. 维护者报告默认读取现有 D1。区域服务测试时可在服务端以只读权限对 community.sqlite 执行 cloudflare/community 下的 report.sql、analytics.sql 或 training.sql。逐局导出查询首批需将 CURSOR 替换为空字符串，后续使用上一页末尾贡献编号与样本编号拼接的 84 位十六进制值。不要公开该接口或报告。
