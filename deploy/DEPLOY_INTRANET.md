# 公司内网部署指南（Stirling-PDF 离线定制版）

> 适用范围：本 fork 构建出的 `stirling-pdf-3.5.0.jar`（core flavor，无登录、全离线）。
> 本文覆盖：Ubuntu 服务器（推荐）/ Windows 运维机两种部署方式、离线依赖清单、反向代理与访问控制、升级流程。

---

## 0. 拓扑（本项目按"内网直连、不做登录"落地）

core flavor 把 `proprietary`（用户库 / 登录 / SSO / License）整块排除了，所以应用**本身没有任何身份认证**。
本项目选择**不加认证，办公网内部直接使用**，因此按下面的方式暴露：

```
办公网用户 ──► http://<服务器IP>:8080         （方案 A，最简，推荐先用这个）
办公网用户 ──► http://pdf.huole.local         （方案 B，套一层无认证 Nginx，好处是 80 端口 + 放宽上传/超时）
```

两条硬性提醒：

* 只在内网开放：**不要**做端口映射到公网，也不要在边界防火墙上放行 8080；
* 应用会处理任意 PDF，属于"可上传内容"的服务，**别把它暴露给不受控网段**。

如果以后需要登录，`deploy/nginx/stirling-pdf.conf` 里有 Basic Auth 版本，加一行 `auth_basic` 即可，见第 4 节。

## 1. 运行环境

| 项 | 要求 |
| --- | --- |
| Java | **JRE/JDK 25**（本构建用 JDK 25 编译，低版本跑不起来） |
| CPU / 内存 | 4C / 8G 起步；`-Xmx4g`（默认上传上限 2 GB，大文件解析吃内存） |
| 磁盘 | 系统 20G + 数据盘；临时文件按并发操作的 PDF 体积估算，建议 ≥50G |
| 端口 | 应用 8080（仅监听 127.0.0.1），对外由 Nginx 443 |

### 1.1 外部命令行依赖（缺了对应功能自动禁用，不会崩）

| 命令 | 用到的功能 | Ubuntu 包 |
| --- | --- | --- |
| `gs`（Ghostscript） | PDF/A 转换、裁剪、OCR 前处理 | `ghostscript` |
| `qpdf` | 压缩、修复、线性化 | `qpdf` |
| `tesseract` | OCR、自动旋转 | `tesseract-ocr` + 语言包 |
| `python3` | 少量脚本类工具（可选） | `python3` |

Office（docx/xlsx/pptx）→ PDF 在 3.x 里是**纯 Java 实现**，不需要装 LibreOffice。

OCR 中文必须额外装语言包：

```bash
sudo apt install -y tesseract-ocr tesseract-ocr-chi-sim tesseract-ocr-eng
# 语言包位置（应用会读这个目录）
ls /usr/share/tesseract-ocr/5/tessdata/chi_sim.traineddata
```

**内网无法 apt 时**（在能上网的同版本机器上备好再拷）：

```bash
# 联网机（Ubuntu 24.04，与目标机同版本同架构）
sudo apt-get install --download-only -y ghostscript qpdf tesseract-ocr tesseract-ocr-chi-sim tesseract-ocr-eng
tar czf offline-deps.tgz -C /var/cache/apt/archives $(ls /var/cache/apt/archives/*.deb | xargs -n1 basename)
# 目标机
tar xzf offline-deps.tgz -C /tmp/debs && sudo dpkg -i /tmp/debs/*.deb
```

JRE 25 同理：从 Temurin 下 `OpenJDK25U-jre_x64_linux_hotspot_*.tar.gz`，解压到 `/opt/jdk-25` 即可，无需安装器。

---

## 2. Ubuntu 部署（推荐）

```bash
# 1) 目录
sudo mkdir -p /opt/stirling-pdf/{app,data}
sudo cp stirling-pdf-3.5.0.jar /opt/stirling-pdf/app/
sudo cp -r ../jdk-25* /opt/jdk-25

# 2) 专用用户
sudo useradd -r -s /usr/sbin/nologin -d /opt/stirling-pdf stirling
sudo chown -R stirling:stirling /opt/stirling-pdf

# 3) systemd
sudo cp deploy/systemd/stirling-pdf.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now stirling-pdf
journalctl -u stirling-pdf -f          # 看到 "OFFLINE MODE active" 即正常
```

首次启动会在 `/opt/stirling-pdf/data` 下生成 `configs/`、`logs/`、`customFiles/`、`pipeline/`、`tessdata/`。

自检：

```bash
curl -s http://127.0.0.1:8080/api/v1/info/status   # {"version":"3.5.0","status":"UP"}
ss -lntp | grep 8080                                # 应只有 127.0.0.1:8080
```

---

## 3. Windows 运维机部署（应急 / 小范围）

没有 NSSM 也能做成开机自启：用计划任务以 SYSTEM 身份在开机时拉起 java。

```powershell
# 管理员 PowerShell，在仓库根目录执行
powershell -ExecutionPolicy Bypass -File deploy\windows\install-service.ps1 `
  -JarPath "C:\stirling\app\stirling-pdf-3.5.0.jar" `
  -JavaExe "C:\stirling\jdk-25\bin\java.exe" `
  -DataDir "C:\stirling\data" -Port 8080
```

脚本会创建计划任务 `StirlingPDF`（开机启动、失败重启）、放行本机防火墙入站，并把工作目录固定到 `-DataDir`。

---

## 4. 反向代理（可选，但建议）

不套 Nginx 也能用（方案 A，直接访问 `http://<IP>:8080`）。套一层的好处：80 端口/域名、放宽上传体积与超时、以后加认证只改代理。

```bash
sudo apt install -y nginx
sudo cp deploy/nginx/stirling-pdf-noauth.conf /etc/nginx/sites-available/stirling-pdf.conf
sudo ln -s /etc/nginx/sites-available/stirling-pdf.conf /etc/nginx/sites-enabled/
# 把 conf 里的 server_name 改成你的内网域名，或直接用 IP 访问
sudo nginx -t && sudo systemctl reload nginx
```

套了代理后，把应用改回只监听回环（更安全）：`--server.address=127.0.0.1`。

### 以后要加认证

| 方案 | 做法 |
| --- | --- |
| Basic Auth | 换用 `deploy/nginx/stirling-pdf.conf`（已含 `auth_basic`），`sudo htpasswd -c /etc/nginx/.htpasswd pdfuser` |
| AD 域账号（HUOLE.COM） | 用 `nginx-ldap-auth-daemon` 或 `oauth2-proxy` + LDAP，`auth_request` 转发 |

### 代理必须放宽的三个参数

```nginx
client_max_body_size 2000m;      # 与 spring.servlet.multipart.max-file-size 对齐
proxy_read_timeout   1200s;      # OCR / 大批量转换很慢，默认 60s 会 504
proxy_request_buffering off;     # 大文件直传，避免 Nginx 先落盘再转发
```

## 5. 离线验证（部署后必做）

```bash
# 1) 进程没有任何对外连接
ss -tnp | grep java          # 只应有 127.0.0.1:8080 的 LISTEN，无 ESTAB

# 2) 抓一次页面加载，确认没有外网请求
curl -s http://127.0.0.1:8080/ | grep -o 'https\?://[^"]*' | sort -u

# 3) 功能抽查
curl -s -o out.pdf -w "%{http_code}\n" -F "fileInput=@sample.pdf" -F "angle=90" \
     http://127.0.0.1:8080/api/v1/general/rotate-pdf
```

浏览器侧可用 `offline-build/verify-offline.mjs`（改 `BASE_URL` 指向服务器）。

---

## 6. 升级流程

1. 按 `OFFLINE_BUILD.md` 第 8 节把新上游版本改好，构建出新 jar；
2. 停服务 → 备份 `/opt/stirling-pdf/data`（配置 + 日志 + 自定义文件）→ 换 jar；
3. 起服务，看 `journalctl` 是否有 `OFFLINE MODE active`；
4. 跑第 5 节的三条自检；
5. 回滚：把旧 jar 拷回、`systemctl restart`，数据目录不用动（同大版本内兼容）。

---

## 7. 可调参数（systemd 环境变量或 settings.yml）

| 变量 | 默认 | 说明 |
| --- | --- | --- |
| `SERVER_PORT` | 8080 | 监听端口 |
| `SPRING_SERVLET_MULTIPART_MAX_FILE_SIZE` | 2000MB | 单文件上限 |
| `SYSTEM_TEMPFILEPATH` / `stirling.tempfiles.directory` | 系统临时目录 | 建议指向数据盘，避免根分区被大文件打满 |
| `JAVA_TOOL_OPTIONS` | — | 建议 `-Xmx4g -XX:MaxMetaspaceSize=1g` |
| `ENDIRECTORY`/`ENDPOINT_*` | 全开 | 关掉不需要的端点可减少攻击面，见 `settings.yml.template` |
