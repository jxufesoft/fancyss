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
