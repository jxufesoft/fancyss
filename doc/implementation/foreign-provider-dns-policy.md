# 海外服务商强制 gfw 解析与 fork 自动更新

## 目标

SmartDNS 将项目认定为海外代理服务集合的域名统一交给 `gfw` 组和
`gfwlist/gfwlist6`，不因 `chnlist`、白名单、节点直连或机场专属规则中的
更具体域名而回到 `chn`。普通国内域名保持原策略。

本功能只改 SmartDNS；ChinaDNS-NG 不变。

## 分类来源

运行时读取 `rules_ng2/meta/presets.json`，收集所有
`policy=proxy` 条目的 `site` 分类，再通过 `geotool` 从
`geosite.dat` 导出域名并去重。当前 34 个分类覆盖 Apple、Google、
社交平台、AI、流媒体、Microsoft、游戏、支付、云服务和代理扩展等。

`direct` 和 `neutral` 分类不进入基础名单。分类由上游规则资产维护，
新增代理分类会自动纳入；geosite 中暂时缺失的分类会跳过并记录日志。

SmartDNS 按最长后缀匹配，因此生成配置前还会扫描当前有效的
`chnlist`、`gfwlist`、黑白名单、节点直连和机场域名。只要这些更具体域名
位于海外服务商后缀之下，就写入最终 `vendor_foreign` 集合。该规则排在其
他规则之后，以同域名后写覆盖的方式强制使用 `gfw`。

最终名单摘要参与 SmartDNS 缓存命名。名单变化会使用新缓存，避免旧的
国内解析结果继续生效。

## fork 更新通道

插件自动更新、规则更新和页面在线版本检查均读取
`jxufesoft/fancyss/3.0`。fork 版本使用
`上游主版本.上游次版本.(上游修订号+10000)`；同一上游版本重复构建时
继续递增末位。该版本始终高于同小版本上游包，避免官方同版本安装包
覆盖自定义功能。

`.github/workflows/sync-upstream-release.yml` 每日受控同步上游：

- 上游无新提交时直接结束；
- 合并冲突时失败，不提交、不发布；
- 仅规则资产变化时只合并到 fork，由规则更新通道分发；
- 代码变化时先运行回归，再递增 fork 版本、重建全部平台包并推送；
- 与现有规则更新工作流共享并发组，避免同时推送。

## DNS 解析测试

“DNS解析测试”新增：

- **测试apple us**：`apple` 分类去重后随机测试最多 100 个域名；
- **测试google us**：`google` 分类去重后随机测试最多 100 个域名。

结果分别写入 `/tmp/upload/dns_cdn_apple_us.txt` 和
`dns_cdn_google_us.txt`。原 Apple China、Google China 测试不变。

## IPv6 透明代理

### 启用前检查

启用前应完成两项准备：

1. 备份路由器的 `.CFG` 设置和 JFFS 分区。该设置保存在插件 DBus 配置中，
   不随源码提交，但恢复整机备份时应包含当前配置。
2. 确认固件存在 `ip6tables` 的 `mangle` 和 `filter` 表，并确认 WAN/LAN
   IPv6 正常。代理节点还必须能够访问目标 IPv6 地址或域名。

插件应用设置时会检查 `ip6tables -t mangle` 和
`ip6tables -t filter`。任一能力缺失时，插件会关闭 IPv6 代理并回退到
IPv4 模式，避免启动失败。

### 开启方法

在 fancyss 设置页勾选 **开启ipv6代理**，然后点击 **保存&应用**。
应用期间插件会重启，状态先显示等待；完成后应显示：

```text
国外IPv4 ✓
国外IPv6 ✓
国内连接 ✓
```

通过路由器终端可确认设置已持久化：

```sh
dbus get ss_basic_proxy_ipv6
```

返回 `1` 表示开启，`0` 表示关闭。配置文件中的
`/tmp/.fss_ipv6_proxy_deferred` 存在时，表示 IPv6 代理因启动环境暂未
就绪而延迟，不应把页面上的暂时勾选视为已生效。

### 开启后的 DNS 行为

开启 IPv6 代理后，SmartDNS 使用 `force-AAAA-SOA no`，不再抑制代理域名
的 AAAA 查询。实际返回的海外 AAAA 仍应按域名进入 `gfw` 组，国内域名
进入 `chn` 组。

可在局域网主机向路由器查询：

```sh
dig @192.168.50.1 www.google.com AAAA +short
dig @192.168.50.1 www.apple.com AAAA +short
dig @192.168.50.1 www.facebook.com AAAA +short
dig @192.168.50.1 www.baidu.com AAAA +short
```

应将示例中的 `192.168.50.1` 替换为实际路由器 LAN 地址。Google、Apple、
Meta 等域名应返回公网 AAAA；百度、QQ、淘宝等应返回国内 AAAA。
`openai.com`、`x.com` 根域在公网没有 AAAA，空结果属于正常现象。

### 透明代理验证

以下命令强制发起 IPv6 连接，用来确认流量不是只完成了 AAAA 解析：

```sh
curl -6 -sS -o /dev/null -w \
  'http=%{http_code} remote_ip=%{remote_ip}\n' \
  https://www.google.com/generate_204

curl -6 -fsSL https://www.cloudflare.com/cdn-cgi/trace
```

Cloudflare trace 中的 `ip` 表示目标看到的出口地址，`loc` 和 `colo`
表示代理出口地区。验证时应同时检查本机 IPv6 地址：若本机使用运营商
地址，而目标看到的是代理节点出口，HTTP 请求的 `remote_ip` 又是目标 IPv6
地址，才能确认 IPv6 请求经过了透明代理，而不是直接走本地运营商。

2026-12-20 在 RT-BE86U、固件 `3006.102.6`、fancyss `3.6.10011`
上实测：

- `ss_basic_proxy_ipv6=1`；
- 页面显示国外 IPv4、国外 IPv6、国内连接全部通过；
- 本机为运营商 `240e:…` IPv6 地址，代理出口为目标看到的美国洛杉矶节点地址；
- `www.google.com/generate_204` 经 IPv6 目标返回 HTTP 204；
- Cloudflare trace 的远端为 Cloudflare IPv6 地址，出口位置为 `US/LAX`；
- Google、Apple、Meta、Microsoft、OpenAI 可用域名、Netflix、Telegram
  均能返回公网 AAAA，百度、QQ、淘宝返回国内 AAAA。

代理节点可能以 IPv4 访问最终目标，因此“客户端到目标使用 IPv6 透明代理”
不等于目标看到的源地址一定是 IPv6。节点出口地址和地区会随订阅切换，
不应写死为固定验证值。

部分 IPv6 站点可能因节点到目标的路由、目标侧 TLS 策略或 IPv6-only
可达性而失败。应同时测试多个代表性站点；单个 TLS 错误不能单独证明
IPv6 透明代理未生效。

### 关闭与回退

取消勾选 **开启ipv6代理** 并再次点击 **保存&应用** 即可关闭。关闭后：

- 页面中的“国外IPv6”状态不再代表 IPv6 流量经过代理；
- SmartDNS 会根据普通代理域名策略处理 AAAA；
- 已经返回给客户端的 AAAA 可能仍被客户端缓存，需要等待 TTL 过期或
  清理客户端与 DNS 缓存。

不能仅依赖关闭 IPv6 代理来保证所有 `gfw` 域名都不返回 AAAA。实测中
关闭该开关时，部分 `gfw` 域名仍返回真实 AAAA。若要求代理域名只使用
IPv4，应在关闭 IPv6 代理后额外确认所有目标域名的 AAAA 均被抑制；
需要 IPv6 访问时则应像本文实测一样保持 IPv6 透明代理开启并验证出口。

## 验证

```sh
sh scripts/tests/smartdns-foreign-policy.sh
sh scripts/tests/dns-test-vendor-us.sh
sh scripts/tests/fork-update-channel.sh
sh scripts/tests/fork-version.sh
sh scripts/tests/smartdns-hot-noipset.sh
sh scripts/tests/dns-cache-reload.sh
```

离线测试覆盖分类发现、缺失分类、后缀覆盖、SmartDNS 三种模式、缓存隔离、
按钮链路、fork 更新地址、版本顺序和受控工作流结构。路由器还需核对
实际分组、按钮输出以及在线更新源。
