---
name: orchard
description: Connect to the CMU ORCHARD GPU cluster (Google Cloud, reached with gcloud compute ssh through IAP) and run this project's Slurm jobs there (gcloud setup check, connection, git sync, hardware and filesystems, partitions, sbatch patterns, monitoring). Use before running or inspecting anything on ORCHARD.
---

# Running on ORCHARD

ORCHARD is CMU's Slurm GPU cluster on Google Cloud (project `cmu-gpu-cloud`). There is no plain `ssh` host: you reach the login node through `gcloud compute ssh` over an IAP tunnel. Once connected it's an ordinary Slurm cluster. Documentation: https://cmu-enterprise.atlassian.net/wiki/spaces/ORCHARD/overview (requires a CMU login, so you may not be able to fetch it; ask the user when you need something from it).

<!-- orchard-setup:start -->
> **Cluster details not confirmed yet.** The partitions and limits in [Partitions and resources](#partitions-and-resources) are placeholders until they're confirmed for this user. On the first connection:
>
> 1. Collect what the user can use (see the commands in that section): partitions, their time limits and GPU types, the user's accounts and QOS, and which `/project` directory they use (`flame` or `community`; see [Hardware and storage](#hardware-and-storage)).
> 2. Show the user a summary and ask permission to update this skill. With permission, replace the placeholder section with the confirmed details, and delete this note (everything from `orchard-setup:start` to `orchard-setup:end`).
<!-- orchard-setup:end -->

Placeholders: `<repo>` is this project's repository name and `<env>` its conda environment. Take them from the local checkout and the local env, and ask the user if the copies on ORCHARD are named differently.

## Check gcloud first

Before the first connection in a session:

1. `command -v gcloud || ls ~/google-cloud-sdk/bin/gcloud`. A non-interactive shell may not have the SDK on `PATH` even when it's installed; if only the second works, call `~/google-cloud-sdk/bin/gcloud` by its full path (or `source ~/google-cloud-sdk/path.bash.inc` in the same command).
2. If gcloud isn't installed, **don't install it yourself**: the installer and the login are interactive. Ask the user to run this in their own terminal:
   ```
   curl -fsSL https://raw.githubusercontent.com/Alex-Shen-CMU/stats-agent-setup/main/gcloud_install.sh | bash
   ```
   It downloads and installs the CLI (they pick the platform; default 64-bit x86 Linux), runs `gcloud init --console-only` to log in, and offers a first connection to ORCHARD.
3. `gcloud auth list --filter=status:ACTIVE --format='value(account)'` must print an account. If it's empty, ask the user to run `gcloud init --console-only` (or `gcloud auth login --no-launch-browser`) themselves.
4. `ls ~/.ssh/google_compute_engine` must exist. If it doesn't, the first `gcloud compute ssh` will generate a key pair and prompt for a passphrase, which hangs a non-interactive session. Ask the user to make the first connection themselves (in Claude Code: type `! gcloud compute ssh ...` with the command below), leaving the passphrase empty.

## Connect

```bash
gcloud compute ssh --zone "us-central1-c" "orchard-login-001" --project "cmu-gpu-cloud" --tunnel-through-iap
```

- Run remote commands with `--command '...'` appended. Each call opens a new IAP tunnel and takes a few seconds, so put related commands into one call (`--command 'cd ~/<repo> && git status -sb && squeue -u $USER'`).
- The remote username is set by gcloud (from the Google account or the local username), not by `~/.ssh/config`. Use `$USER` and `~` in remote commands instead of hard-coding a name.
- Copy files with `gcloud compute scp --zone "us-central1-c" --project "cmu-gpu-cloud" --tunnel-through-iap <src> orchard-login-001:<dest>` (add `--recurse` for directories). Prefer git for code.
- Repo: `~/<repo>`. If it isn't there, ask the user before cloning it.
- A plain `--command` doesn't source `.bashrc`, so activate the env explicitly in every remote command and sbatch payload (find conda with `bash -lc 'which conda'` and adjust):
  ```bash
  source ~/miniconda3/etc/profile.d/conda.sh && conda activate <env>
  ```
  If `<env>` doesn't exist on ORCHARD, create it to match the local env (same package versions) instead of installing into `base`.
- Check where the project writes outputs, caches and checkpoints (config defaults, environment variables), and make sure they resolve to paths on ORCHARD, not local or other-cluster paths.

## Sync before running anything

These are the same rules as on wright (also in the `wright` skill).

1. Locally: `git pull`. Stop if local is behind remote **and** has uncommitted work, or if histories diverged.
2. On ORCHARD: `git fetch && git status -sb`. The checkout must be on the default branch (`main` or `master`). If it's on another branch, ask the user before doing anything.
3. Make code changes locally, smoke test locally, commit (with the prefix CLAUDE.md specifies), push, then `git pull --ff-only` on ORCHARD. Never edit code directly on ORCHARD.
4. Tell the user about any branch on ORCHARD or GitHub that isn't present locally.

## Hardware and storage

From the ORCHARD documentation ([overview](https://cmu-enterprise.atlassian.net/wiki/spaces/ORCHARD/overview), [filesystems](https://cmu-enterprise.atlassian.net/wiki/spaces/ORCHARD/pages/3657531485/Filesystems+on+the+ORCHARD+Cluster)).

Every compute node: 8 x NVIDIA H100 80GB HBM3, 208 CPU cores (Intel Xeon Platinum 8481C, x86_64), 1842 GB RAM, Google IPU Fabric interconnect (200 Gbps+), Ubuntu 24.04, Slurm.

| Path | Size / quota | Visible from | Notes |
|---|---|---|---|
| `/home` (`~`) | 25 GB hard quota | login + compute | Code, envs, small files. Keep datasets and checkpoints elsewhere. |
| `/tmp` | 6 TB local SSD per node | compute only | Fastest IO. Scratch for running jobs: stage data in at job start and copy results out before the job ends. |
| `/project/flame` | 30 TB shared by FLAME members; 100 GB guaranteed per user | login + compute | Users over 100 GB may have files deleted every Monday. |
| `/project/community` | 10 TB shared by the community partitions | login + compute | **Wiped completely every two weeks** (schedule on the ORCHARD wiki). Never the only copy of anything. |
| Google Cloud bucket | unlimited (paid), 5 TB max per file | login + compute, by bucket identifier | Provisioned per user; costs billed to an Oracle string. Ask the user before writing to one. |

- Which `/project` directory applies depends on whether the user is in FLAME or on the community partitions; confirm it during setup.
- Before writing large outputs, check the destination's quota and cleanup rule above, and tell the user if results would land somewhere that gets wiped.

## Partitions and resources

**Not yet confirmed for this user** (see the note at the top). Find out with:

```bash
sinfo -s                                    # partitions and node counts
sinfo -o '%P %l %G %c %m %D'                # partition, time limit, GPUs (gres), CPUs, memory, nodes
sacctmgr -nP show assoc user=$USER format=account,partition,qos   # what this user may submit to
sacctmgr -nP show qos format=name,maxwall,maxtresperuser          # QOS limits
df -h ~ /project/* 2>/dev/null ; ls -ld /project/*                 # home usage and which /project dirs this user can reach
```

Record the results here, with the user's permission:

| Partition | GPUs per node (type) | Time limit | Account / QOS | Use for |
|---|---|---|---|---|
| `<partition>` | `<n>` x `<gpu>` | `<limit>` | `<account>` | `<use>` |

- Project storage: `<project path>` (`/project/flame` or `/project/community`).
- Until this is filled in, ask the user which partition and account to use; never guess.
- Request only the GPUs the job uses, and keep CPU-only work off GPU nodes unless the user says otherwise.

## Submitting

- If the work is for a GitHub issue, prefix every job name with `gi<issue>_` (e.g. `gi54_train`) so jobs can be traced back to it. Jobs that aren't for an issue get no prefix.
- Write logs to an absolute path under the repo (`--output=$HOME/<repo>/slurm_logs/<name>_%j.out`), and make sure the directory exists.
- In `--wrap`, keep the payload in `bash -lc '...'`: `--wrap` runs under `sh`, where `source` doesn't exist.
- Long training must resume from a checkpoint and be resubmittable with the same config.
- Chain stages with `--dependency=afterany:<jobid>` rather than a blocking driver job.

## Monitoring

- Judge completion from the run's output files (final checkpoints, metrics, summaries), not from `sacct`/`squeue` state.
- Poll infrequently: every check is a new IAP tunnel. Batch all status checks into one `--command`.
- The `claude-followup` skill is written for wright. Don't chain followups on ORCHARD unless the user confirms `claude` is installed and logged in there.
- Leave outputs on ORCHARD and tell the user where they are. When pulling figures/tables to local, preserve the path relative to the repo root.

## Debugging reference

Look up by what you see. Rows may also link to a GitHub issue in the user's own project (its description ends with a Resolution section).

| Symptoms | Cause | Fix |
|---|---|---|
| `gcloud: command not found` though the user installed it | the SDK's PATH line is only in interactive shell startup files | call `~/google-cloud-sdk/bin/gcloud`, or `source ~/google-cloud-sdk/path.bash.inc` first |
| `gcloud compute ssh` hangs with no output on the first run | it's generating `~/.ssh/google_compute_engine` and waiting for a passphrase | stop; ask the user to run the first connection in their own terminal |
| `You do not currently have an active account selected` / `Reauthentication required` | gcloud isn't logged in, or the login expired | ask the user to run `gcloud auth login --no-launch-browser` |
| `failed to connect to backend` / `4033: 'not authorized'` from IAP | the account lacks IAP tunnel access on `cmu-gpu-cloud`, or it's the wrong account | check `gcloud auth list`; if it's the right account, the user must ask the ORCHARD admins for access |
| `Enter passphrase for key '.../google_compute_engine'` | the key was created with a passphrase | ask the user to load it into `ssh-agent`, or to recreate the key without one |
