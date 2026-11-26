# 离线定制版 Stirling-PDF（Offline Build）

本仓库是 [Stirling-Tools/Stirling-PDF](https://github.com/Stirling-Tools/Stirling-PDF) 的定制 fork，目标有三个：

1. **完全离线**：删除所有联网、登录、在线更新、远程请求相关功能，运行时**不发起任何网络连接**；
2. **修复 PDF 文字编辑**：编辑时文字不显示、光标错乱的问题；
3. **可持续跟进上游**：把改动固化成补丁 + 检查清单，作者发布新版本时可以照着再改一遍（见第 7 节）。

基线：upstream `main`，2026-11-26（`version=3.5.0`，Spring Boot 4.1.2 / PDFBox 3.0.8）。
所有改动都在 `git log` 与 `offline-build/patches/` 里可查。

---

## 1. 结论速览

| 项目 | 结果 |
| --- | --- |
| 构建 | `BUILD SUCCESSFUL`，产出 `app/core/build/libs/stirling-pdf-3.5.0.jar`（约 235 MB，含 React 前端） |
| 启动 | 本地 5–15 秒启动，`OFFLINE MODE active` 日志出现 |
| 外联 | 浏览器端 0 个外部请求；JVM 仅 1 个 LISTEN 套接字，0 个 ESTABLISHED |
| 核心功能 | 上传 / 旋转 / 文字编辑 / 转换等 PDF 功能全部本地可用 |
| 登录 | core flavor 不包含任何登录、用户库、SSO、License 校验代码 |

---

## 2. 为什么用 `core` flavor（而不是逐个删企业功能）

上游从 3.x 起把产品拆成三个 Gradle 模块，`settings.gradle` 用 `STIRLING_FLAVOR` 选择：

* `:common` + `:stirling-pdf`（`app/core`）：核心 PDF 功能，构建时即 `disableAdditional=true`；
* `:proprietary`（`app/proprietary`）：登录 / 用户库 / License / OAuth2 / SAML / 企业审计 / MCP / 连接器；
* `:saas`（`app/saas`）：云端账号、支付。

**登录、OAuth2、SAML、License 校验、云端账号全部位于 `:proprietary` / `:saas`**，core flavor 不会编译进去。因此用

```bash
-PSTIRLING_FLAVOR=core
```

构建，就已经从字节码层面去掉了「登录 / 在线更新 / 账号」这一类功能，比逐个文件删除更彻底、冲突更小。剩下的 core/common 里的外联点见第 3 节，逐个处理。

---

## 3. 改动清单（后端）

| # | 功能 | 位置 | 处理 |
| --- | --- | --- | --- |
| 1 | 登录 / 用户库 / SSO / OAuth2 / SAML / License | `app/proprietary/**`、`app/saas/**` | 通过 `-PSTIRLING_FLAVOR=core` 整体不参与编译 |
| 2 | PostHog 产品分析（HTTPS 上报到 `eu.i.posthog.com`） | `common/.../configuration/PostHogConfig.java`、`PostHogClientFactory.java`、`PostHogLoggerImpl.java`、`common/.../service/PostHogService.java` | 删除三个客户端类与 `com.posthog.java:posthog` 依赖；`PostHogService` 改为**空实现**（保留方法签名，6 处业务调用点零改动，`captureEvent` 不再做任何事） |
| 3 | `posthog.api.key` / `posthog.host` | `app/core/src/main/resources/application.properties` | 删除（密钥不再进产物） |
| 4 | Scarf / PostHog / analytics 开关 | `common/.../configuration/AppConfig.java` | `scarfEnabled()` / `posthogEnabled()` / `analyticsEnabled()` 三个 Bean 恒定返回 `false`，配置无法再打开 |
| 5 | Telegram 机器人（长轮询 `api.telegram.org`） | `app/core/.../config/TelegramBotConfig.java`、`service/telegram/**`（含 `TelegramPipelineBot`）、对应测试 | 整包删除；`org.telegram:telegrambots` 依赖移除 |
| 6 | TSA 文档时间戳（POST 到 DigiCert/Sectigo/FreeTSA…） | `app/core/.../controller/api/security/TimestampController.java` | 入口直接返回 `503 Offline build: remote timestamp (TSA) requests are disabled` |
| 7 | 证书链 AIA / OCSP / CRL 在线抓取 | `app/core/.../service/CertificateValidationService.java` | 不再设置 `ocsp.enable / com.sun.security.enableCRLDP / enableAIAcaIssuers`；`allowAIA=true` 只打警告 |
| 8 | 远程信任列表下载（EUTL / AATL） | 同上 `downloadTrustList()` | 直接返回 `null`（调用方本就把它当可选信任源跳过），零网络 |
| 9 | **兜底：JVM 级出网阻断** | 新增 `common/.../offline/OfflineInetAddressResolverProvider.java` + `common/src/main/resources/META-INF/services/java.net.spi.InetAddressResolverProvider`、`common/.../offline/OfflineNetworkGuard.java`；`SPDFApplication.main` 首行调用 `install()` | 通过 JDK 的 `InetAddressResolverProvider` SPI 拦截 **所有** DNS 解析：非本机域名一律抛 `UnknownHostException` 并打 WARNING 日志；同时把 `ProxySelector` 固定为 `NO_PROXY`，`HTTP(S)_PROXY` 环境变量不再起作用。即使将来上游新增了联网代码，也出不去 |

> 兜底机制是本方案的关键：前 8 项是「删代码」，第 9 项是「物理断路」。验证时只要能启动、能干活，就等于证明没有代码在偷偷解析外网域名。

`-Dstirling.offline.disabled=true` 可以临时关闭第 9 项，仅供开发排障用。

### 故意保留、但已不可能出网的东西

| 位置 | 说明 |
| --- | --- |
| `ApiDocService`（`RestTemplate` → `http://localhost:<port>/v1/api-docs`） | 只访问本机端口，用于生成 OpenAPI，不走 DNS |
| `InternalApiClient`（`RestTemplate` → localhost） | 进程内自调用 |
| `GeneralUtils.isURLReachable` | 仅表单校验用，core 里没有业务调用方；即使被调用也会被第 9 项拦住 |
| `static/...` 里的文档/下载/隐私政策链接 | 纯 `<a href>`，用户点了才会由浏览器打开，应用自身不请求 |

---

## 4. 改动清单（前端）

| # | 功能 | 位置 | 处理 |
| --- | --- | --- | --- |
| 1 | PostHog 前端埋点（`posthog-js`） | `frontend/src/editor/core/hooks/usePosthogTracking.ts` | 改为空 hook，删掉 `import("posthog-js")` 动态导入（连 chunk 都不再产出）；`services/analytics.ts` 因此永不 publish client，所有 `capture()` 变成 no-op |
| 2 | Microsoft 登录重定向页（MSAL） | `frontend/vite.config.ts` | 构建入口移除 `msal-redirect`，页面不再打包发布 |
| 3 | OneDrive 打开/保存（MSAL + Graph） | `frontend/src/editor/core/services/oneDrivePickerService.ts` → `getOneDriveConfig()` | 恒定返回 `null`，UI 自动隐藏入口 |
| 4 | Google Drive 打开/保存（OAuth + `googleapis.com`） | `frontend/src/editor/core/services/googleDrivePickerService.ts` → `getGoogleDriveConfig()` | 同上，恒定返回 `null` |

后端 `analyticsEnabled=false` 会让前端 `config.enableAnalytics` 为 false，形成第二重保险。

---

## 5. 文字编辑修复（光标错乱 / 文字不显示）

### 现象

在 PDF 文字编辑器里点进一段文字直接打字时：

* 输入的字**看不见**，要等一两百毫秒后才「跳」出来；
* 这段时间里**光标位置和页面上的字形对不上**（看着像错位/漂移）；
* 快速连续输入时更明显。

### 根因

编辑框是一个覆盖在页面位图上的 `contentEditable` 层（`TextRunOverlay`）。页面位图里的字形是 PDF 自己的字体渲染出来的，比 CSS 近似字体更准，所以覆盖层平时把文字设成 `transparent`，只显示光标，让用户看位图里的字：

```tsx
// 修改前
const showsGlyphs = (dragging || stalled) && !invisible;
```

`stalled` 只有在「这个 run 落后于自己的页面重绘」超过停顿阈值后才为真。也就是说，**从敲下第一个字符到引擎重新测量并重绘位图之间的这段时间（通常几十到几百毫秒），覆盖层是透明的，而位图里还是旧文字**——新输入的字既不在位图里，也不在覆盖层里，于是「文字不显示」；光标却已经按新文本前进，停在位图里并不存在的字形上，于是「光标错乱」。

### 修复

把「编辑框里的文本已经和页面位图不一致」这个状态也算作必须自绘的条件，并把这个判断抽成纯函数便于测试：

`frontend/src/editor/core/tools/pdfTextEditor/util/glyphVisibility.ts`（新增）

```ts
export function shouldShowGlyphs({ dragging, stalled, edited, invisible }) {
  if (invisible) return false;          // OCR 隐形文字层永远不画
  return dragging || stalled || edited; // edited = 文本已改但位图还没跟上
}
```

`frontend/src/editor/core/tools/pdfTextEditor/components/TextRunOverlay.tsx`

```tsx
const editedNotRasterised = touched && !freshExact;
const showsGlyphs = shouldShowGlyphs({ dragging, stalled, edited: editedNotRasterised, invisible });
```

同时把「按框宽拉伸文字」的 `fit` 限制回只用于拖拽/卡顿的预览态，避免输入中的字被 `scaleX` 压扁、连带光标一起缩放：

```tsx
const chipPreview = dragging || stalled;
const fit = !exact && chipPreview && singleLine ? fitTextToWidth(...) : NO_FIT;
```

自绘时组件本来就会铺一层与页面同色的遮罩（`maskColor`），所以旧位图字被盖住，不会出现重影；引擎重测完成后 `freshExact` 有值，`showsGlyphs` 复位为 false，画面切回位图的清晰字形。

### 验证

* 新增单测 `util/glyphVisibility.test.ts`（4 条）：覆盖「未编辑不画 / 已编辑必画 / 拖拽与卡顿仍画 / OCR 层永不画」。
* 回归：文字编辑器 2,490 条单测 + 573 条 stubbed e2e（含 `caret-drift`、`edit-mask`、`clip-path`、`clipped-image`、`double-edit`）全绿。

---

## 6. 构建

```bash
# 依赖（Windows 实测）
#   JDK 25           -> JAVA_HOME
#   Gradle 9.7.1     -> 见 gradle/wrapper（CI 里直接 ./gradlew）
#   Node 22 + npm    -> 前端

export JAVA_HOME=/path/to/jdk-25
gradle -PSTIRLING_FLAVOR=core -PbuildWithFrontend=true :stirling-pdf:bootJar
```

产物：`app/core/build/libs/stirling-pdf-3.5.0.jar`

> 本 fork 把 `app/core/build.gradle` 里前端构建从 `task frontend:build:<mode>` 改成直接调用
> `npx tsx scripts/setup-env.mts --<mode>` + `npx vite build --mode <mode>`，
> 这样 Gradle 构建不再依赖 go-task CLI。产物与 Taskfile 方式一致。

只编后端（不要 UI，省 8 分钟）：

```bash
gradle -PSTIRLING_FLAVOR=core :stirling-pdf:bootJar
```

---

## 7. 离线运行验证

```bash
java -jar stirling-pdf-3.5.0.jar --server.port=8089
```

1. 启动日志出现 `OFFLINE MODE active: DNS lookups for non-local hosts are refused, proxies disabled`；
2. 进程网络状态（PowerShell）：

   ```powershell
   $p = Get-Process java | Sort-Object StartTime | Select-Object -Last 1
   Get-NetTCPConnection -OwningProcess $p.Id
   ```

   预期：只有 `Listen:8089`，没有任何 `Established / SynSent`；
3. 浏览器审计（`offline-build/verify-offline.mjs`，Playwright）：打开首页、文字编辑器、merge/compress/ocr 三个工具页，记录**所有**请求 —— 预期 `EXTERNAL REQUESTS: none`；
4. 功能抽查：`POST /api/v1/general/rotate-pdf` 返回 200 且 PDF 有效；`POST /api/v1/security/timestamp-pdf` 返回 503（离线版禁用 TSA）。

---

## 8. 跟随上游更新（重点）

上游更新后，**不要**重新手工删一遍，按下面的流程走：

### 8.1 接上新的 upstream

```bash
git remote add upstream https://github.com/Stirling-Tools/Stirling-PDF.git   # 只需一次
git fetch upstream
git checkout main
git rebase upstream/main          # 冲突集中在下面 8.3 列出的文件
```

### 8.2 重新应用离线补丁

```bash
bash offline-build/apply-offline-patches.sh          # 逐条 git apply -3
# 冲突时：保留上游新逻辑，把第 3 节的「处理」再说一遍（通常是继续删调用、继续返回 false/503）
```

补丁文件在 `offline-build/patches/`，编号与第 3、4 节的表格一一对应。

### 8.3 必须逐项复核的地方（上游改动最容易冲突/遗漏）

| 检查项 | 命令 / 位置 |
| --- | --- |
| 新增的遥测/分析 SDK | `grep -rn -i "posthog\|sentry\|telemetry\|analytics" app/*/build.gradle app/*/src/main` |
| 新增的 HTTP 客户端 | `grep -rn "HttpClient\|RestTemplate\|RestClient\|OkHttp\|openConnection\|URL(" app/common/src/main app/core/src/main` |
| 新的云端盘 / OAuth / SSO 入口 | `grep -rn -i "oauth\|saml\|onedrive\|google.*drive\|msal" app frontend/src` |
| 自动更新 / 版本检查 | `grep -rn -i "checkUpdate\|latestVersion\|api.github\|releases/latest" app frontend/src` |
| OCR 语言包是否改为在线下载 | `grep -rn "tessdata" app/core/src/main`（必须只读本地目录） |
| 兜底 SPI 文件还在 | `app/common/src/main/resources/META-INF/services/java.net.spi.InetAddressResolverProvider` |
| 前端外链请求 | `grep -rn "fetch(\"http\|new WebSocket\|sendBeacon" frontend/src` |

### 8.4 重新构建 + 重新验证

```bash
gradle -PSTIRLING_FLAVOR=core -PbuildWithFrontend=true :stirling-pdf:bootJar
node offline-build/verify-offline.mjs      # 必须 EXTERNAL REQUESTS: none
```

### 8.5 刷新补丁

改完之后，把新的差异重新导出：

```bash
bash offline-build/refresh-patches.sh      # 按路径分组重新生成 patches/*.patch
```

---

## 9. 内网部署

`deploy/` 目录是可直接用的部署套件，完整说明见 **`deploy/DEPLOY_INTRANET.md`**：

| 文件 | 用途 |
| --- | --- |
| `deploy/systemd/stirling-pdf.service` | Ubuntu 服务单元（只监听 127.0.0.1，数据/日志/tmp 全在 `/opt/stirling-pdf/data`） |
| `deploy/nginx/stirling-pdf.conf` | 反代 + Basic Auth + 2000m 上传 + 1200s 超时 |
| `deploy/windows/install-service.ps1` | Windows 运维机开机自启（计划任务，无需 NSSM） |

**注意**：core flavor 没有登录功能，应用本身任何认证都没有，必须靠 Nginx 那层 Basic Auth（或 AD/LDAP）挡住，并且应用只监听回环地址。

已实测的部署参数：`--server.address=127.0.0.1 --server.port=8090` + `STIRLING_TEMPFILES_DIRECTORY=<data>/tmp` → 进程只 LISTEN `127.0.0.1:8090`，`configs/customFiles/logs/pipeline` 全部生成在工作目录下，`/api/v1/info/status` 返回 UP。

## 9. 已知限制

* 文档时间戳（TSA）、OneDrive / Google Drive 打开保存、任何云端账号登录：**不可用**（离线版的必然结果）；
* 企业版功能（多用户、审计、License、MCP 连接器）不在编译产物中；
* OCR 只使用本地 `tessdata` 目录里的语言包，需要离线拷贝；
* 首次启动仍会在 `./configs` 下创建本地 H2 库与配置文件（纯本地文件，无网络）。

---

## 10. 验证记录（2026-11-26）

| 项 | 结果 |
| --- | --- |
| 构建 | `gradle -PSTIRLING_FLAVOR=core -PbuildWithFrontend=true :stirling-pdf:bootJar` → `BUILD SUCCESSFUL`，`app/core/build/libs/stirling-pdf-3.5.0.jar` = 235 MB（含 SPA） |
| 启动 | `Started SPDFApplication in 5.497 seconds`，日志首行为 `OFFLINE MODE active: DNS lookups for non-local hosts are refused, proxies disabled` |
| 进程套接字 | `Get-NetTCPConnection -OwningProcess <pid>` → 只有 1 条 `Listen:8089`，`Established/SynSent` = 0 |
| 浏览器审计 | `offline-build/verify-offline.mjs` 遍历首页 + 文字编辑器 + merge/compress/ocr → `EXTERNAL REQUESTS: none`，`FAILED REQUESTS: none` |
| 核心功能 | `POST /api/v1/general/rotate-pdf` = 200，返回 1.7 KB 有效 PDF |
| 状态接口 | `GET /api/v1/info/status` = 200 `{"version":"3.5.0","status":"UP"}` |
| TSA 时间戳 | `POST /api/v1/security/timestamp-pdf` = 503 `Offline build: remote timestamp (TSA) requests are disabled` |
| URL→PDF | `POST /api/v1/convert/url/pdf` = 403/disabled（离线版恒定关闭） |
| 前端单测（文字编辑器） | 2,490 条全部通过 |
| 前端 e2e（stubbed） | 573 条（571 通过 / 2 skipped），含 caret-drift、edit-mask、clip-path、clipped-image、double-edit |
| 新增单测 | `util/glyphVisibility.test.ts` 4 条通过 |
| 补丁自检 | `git apply --check --reverse` 对 7 个补丁全部 OK |

验证脚本与截图：`offline-build/verify-offline.mjs`（跑法见第 7 节）。
