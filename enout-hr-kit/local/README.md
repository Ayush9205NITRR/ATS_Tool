# Run Enout HR on your Mac (localhost)

## Once: install Docker (Colima, no Docker Desktop needed)
```bash
brew install colima docker docker-compose
```
```bash
colima start --cpu 4 --memory 6 --disk 40
```
Use `--memory 4` on an 8 GB Mac.

## Get the kit
```bash
git clone -b claude/gallant-ptolemy-luo16h https://github.com/Ayush9205NITRR/ATS_Tool.git
```
```bash
cd ATS_Tool/enout-hr-kit/local
```

## Start
```bash
./run_local.sh --demo
```
- **First time:** 20–40 minutes, while it installs Frappe HR v15. It prints progress, then `Frappe HR is running → http://localhost:8000`.
- **`--demo`** also loads sample data:
  - 6 people with roles (Admin, HR, Manager, Employees)
  - OL/CL/SL/AL balances "from Keka"
  - a week of eSSL attendance (simulated device)

  Leave out `--demo` to start empty.

Open **http://localhost:8000** and log in as `Administrator` / `admin`.
The sample people's passwords are in `../output/initial_passwords.csv`.
Employees use **http://localhost:8000/hrms**, the phone view.

## Everyday
| Do | Command |
|---|---|
| Start again (after a reboot) | `colima start` then `./run_local.sh` (about 30 s) |
| Stop (data is kept) | `./run_local.sh --stop` |
| Run the 40-check test | `./run_local.sh --test` |
| Delete everything | `./run_local.sh --reset` |

## If something goes wrong
| You see | Fix |
|---|---|
| `Docker is not running` | `colima start --cpu 4 --memory 6` |
| `credsStore … Docker Desktop` | Run the `sed` command it prints (a leftover Docker Desktop setting) |
| Mac gets hot or slow on the first start | Normal while it builds; later starts are light |
| `the frappe container stopped` | Send the last 40 log lines it prints |

Local is for trying it out. For real use by the team, see `../GO_LIVE.md`: a server that stays on, plus a Cloudflare Tunnel.
