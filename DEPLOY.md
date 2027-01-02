# 在 Windows 电脑上部署 KODE SCOUT

这份说明写给在这台电脑上运行的 Claude Code。请用简体中文和使用者沟通，一次只请使用者做一件事，说清楚按哪里。能自己做的就自己做。

## 目标

系统在 Docker Desktop 里运行，网址是 http://localhost:3000 ，只有这台电脑打得开。资料载入完成，使用者建立了自己的账号，桌面有图标可以再次启动。

## 规则

- **密钥不进聊天。** 不要请使用者把密钥贴给你，也不要读取或显示 `.env` 的内容。请使用者双击 `keys-windows.bat` 自己贴。
- **不要运行 `docker compose down -v`，也不要删除 `kode-scout_db` 和 `kode-scout_files`。** 客户资料都在里面。平时停止系统用 `docker compose stop`。
- `.env` 里的 `POSTGRES_PASSWORD` 在第一次启动后不能改，否则系统连不上数据库。
- 安装软件、重新开机、改系统设置之前，先告诉使用者并得到同意。Docker Desktop 的条款由使用者自己接受。
- 不要把 3000 端口开放到网络上，不要关掉防火墙或杀毒软件。
- 不要替使用者建立系统账号、Tavily 账号或 Google 账号。
- 改代码之前先读 `AGENTS.md`。

## 步骤

1. **检查电脑。** 在 PowerShell 里看：Windows 10 22H2 或 11；内存（建议 8 GB 以上）；C 盘剩余空间（建议 30 GB 以上）；虚拟化是否开启（`systeminfo`）；3000 端口有没有被占用（`Get-NetTCPConnection -LocalPort 3000`）。
2. **放到固定的位置。** 建议 `%USERPROFILE%\KODE-SCOUT`。不要放在 OneDrive、桌面或临时文件夹里。如果那里已经有 `.env`，表示装过，要保留它。
3. **安装 Docker Desktop**（`docker info` 能回答就跳过）。得到同意后：
   - `wsl --status` 失败时，用管理员权限运行 `wsl --install --no-distribution`。
   - `winget install --exact --id Docker.DockerDesktop`。
   - 请使用者重新开机，打开 Docker Desktop，接受条款，等它显示 Running。开机后要回到这一步，请先告诉使用者重开后怎样继续这个对话。
4. **启动。** 在项目文件夹运行：
   ```powershell
   $env:SCOUT_NO_PROMPT = '1'
   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\windows\start.ps1
   ```
   这会建立 `.env`、构建镜像、建立数据库，再下载约 76.8 万条公开商家资料。第一次要下载好几 GB，请放在后台运行并看输出。可以重复运行，不会覆盖资料。
5. **密钥。** 请使用者双击 `keys-windows.bat`：先贴 Gemini 密钥，再贴 Tavily 密钥，没有就按 Enter 跳过。它会检查 Gemini 密钥，然后重启系统。
6. **桌面图标。** 建立一个叫 `KODE SCOUT` 的快捷方式，指向 `start-windows.bat`，起始位置是项目文件夹。
7. **建立账号。** 打开 http://localhost:3000 ，请使用者自己填。第一个账号建立后，注册就会关闭。

## 验收

逐项确认，没有做到的要直接告诉使用者：

- `docker compose ps`：`db`、`web`、`worker` 都在运行，`db` 是 healthy。`migrate` 结束是正常的。
- `docker compose exec -T db psql -U scout -d scout -tAc "select status, rows from dataset_syncs"`：有一行 `succeeded`，约 76 万。
- 请使用者在“找商家”输入“怡保没有网站的牙科诊所”，应该看到结果；“商家地图”看得到马来西亚。
- 有 Gemini 密钥时，在一个客户里写一份信息草稿。页面会说明是 AI 还是内置模板写的，用不了 AI 时也会说明原因。
- 双击 `backup-windows.bat`，`backups` 里出现新的文件夹。
- 重新开机后双击桌面图标，系统能再打开，资料还在。

## 出问题时

| 现象 | 处理 |
| --- | --- |
| `docker info` 失败 | Docker Desktop 没有打开，或 WSL 太旧：`wsl --update` |
| 提示虚拟化没有开启 | 要在 BIOS 里开启。给使用者这台电脑型号的步骤，由使用者操作 |
| 3000 端口被占用 | 找出是哪个程序，问使用者能不能关。不要自己关掉它 |
| `migrate` 失败 | `docker compose logs migrate`。写着 password authentication failed，就是 `.env` 换过密码，要找回原来的 `.env` |
| 资料下载中断 | 再运行第 4 步 |
| 内存不够、很慢 | 载入资料时 `worker` 用到约 1.5 GB，`db` 约 0.7 GB。关掉其他程序再试 |

## 已经测过和没有测过的

启动、更新、贴密钥和备份的脚本在 Linux 上用 PowerShell 7 跑过，也检查过和 Windows PowerShell 5.1 的语法兼容。**还没有在真正的 Windows 电脑上跑过。** 脚本有错就修脚本，并告诉使用者改了什么。

`RESUME.md` 是项目目前的状态，`PROGRESS.md` 写明每个功能做到什么程度，`TASKS.md` 是还没做的事。
