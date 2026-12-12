#!/usr/bin/env bash
# Publish Kurabu PR screenshots and a recording onto the orphan branch
# pr-evidence, then print Markdown that uses immutable raw URLs.
#
# Usage: scripts/publish-pr-evidence.sh <evidence-dir> [slug]
#
# The slug defaults to the current branch name with "/" replaced by "-".
# PNGs are scaled to at most 720px wide. Each mp4 becomes a GIF (10 fps,
# 480px wide) and a smaller mp4. UI dumps (*.xml) and NOTES.txt are scanned
# and then left out. The current checkout is not switched. Push is
# fast-forward only. Credentials come from GH_TOKEN or from mise at the
# repo root; the temporary worktree does not need its own token.

set -euo pipefail
set +x

export GIT_TERMINAL_PROMPT=0

if [[ $# -lt 1 || $# -gt 2 ]]; then
  echo "usage: scripts/publish-pr-evidence.sh <evidence-dir> [slug]" >&2
  exit 1
fi

repo_root=$(git rev-parse --show-toplevel)
cd "$repo_root"

evidence_dir=$(readlink -f -- "$1")
if [[ ! -d "$evidence_dir" ]]; then
  echo "evidence dir not found: $evidence_dir" >&2
  exit 1
fi

if [[ $# -eq 2 ]]; then
  slug=$2
else
  slug=$(git rev-parse --abbrev-ref HEAD)
  slug=${slug//\//-}
fi

if [[ ! "$slug" =~ ^[A-Za-z0-9._-]{1,120}$ ]]; then
  echo "slug must be one path segment of letters, numbers, dots, underscores, or hyphens" >&2
  exit 1
fi

for cmd in git ffmpeg gh; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "missing command: $cmd" >&2
    exit 1
  fi
done

parent_head=$(git rev-parse HEAD)
parent_branch=$(git rev-parse --abbrev-ref HEAD)
if [[ "$parent_branch" == "pr-evidence" ]]; then
  echo "refusing to run from a checkout of pr-evidence" >&2
  exit 1
fi

scan_tree() {
  local root=$1
  local label=$2
  local env_file=${KURABU_MAL_CLIENT_ENV:-$HOME/.config/kurabu/mal-client.env}
  local pass_file=${KURABU_MAL_PASSWORD_FILE:-$HOME/.config/kurabu/mal-test-password}
  local client_id="" client_secret="" mal_password="" line hits=0 file

  if [[ ! -f "$env_file" || ! -f "$pass_file" ]]; then
    echo "secret-scan: credential files missing; refusing to publish" >&2
    return 1
  fi

  while IFS= read -r line || [[ -n "$line" ]]; do
    line=${line%$'\r'}
    case "$line" in
      export\ *) line=${line#export } ;;
    esac
    case "$line" in
      CLIENT_ID=*) client_id=${line#CLIENT_ID=} ;;
      CLIENT_SECRET=*) client_secret=${line#CLIENT_SECRET=} ;;
    esac
  done <"$env_file"

  client_id=${client_id#\"}
  client_id=${client_id%\"}
  client_id=${client_id#\'}
  client_id=${client_id%\'}
  client_secret=${client_secret#\"}
  client_secret=${client_secret%\"}
  client_secret=${client_secret#\'}
  client_secret=${client_secret%\'}

  IFS= read -r mal_password <"$pass_file" || true
  mal_password=${mal_password%$'\r'}

  if [[ ${#client_id} -lt 8 || ${#client_secret} -lt 8 || ${#mal_password} -lt 8 ]]; then
    echo "secret-scan: credential values unusable; refusing to publish" >&2
    unset client_id client_secret mal_password line
    return 1
  fi

  while IFS= read -r -d '' file; do
    if grep -a -E -q '@gmail\.com' -- "$file"; then
      echo "secret-scan: gmail address in ${file#"$root"/} (${label})" >&2
      hits=1
    fi
    if grep -a -F -q -e "$client_id" -- "$file"; then
      echo "secret-scan: client id in ${file#"$root"/} (${label})" >&2
      hits=1
    fi
    if grep -a -F -q -e "$client_secret" -- "$file"; then
      echo "secret-scan: client secret in ${file#"$root"/} (${label})" >&2
      hits=1
    fi
    if grep -a -F -q -e "$mal_password" -- "$file"; then
      echo "secret-scan: mal password in ${file#"$root"/} (${label})" >&2
      hits=1
    fi
    if grep -a -E -q 'ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}' -- "$file"; then
      echo "secret-scan: github token pattern in ${file#"$root"/} (${label})" >&2
      hits=1
    fi
  done < <(find "$root" -type f -print0)

  unset client_id client_secret mal_password line
  if [[ "$hits" -ne 0 ]]; then
    return 1
  fi
  echo "secret-scan: ${label} clean" >&2
}

encode_gif() {
  local src=$1 dest=$2 width=$3 fps=$4
  local palette
  palette=$(mktemp --suffix=.png)
  ffmpeg -y -v error -i "$src" \
    -vf "fps=${fps},scale=${width}:-2:flags=lanczos,palettegen=stats_mode=diff" \
    "$palette"
  ffmpeg -y -v error -i "$src" -i "$palette" \
    -lavfi "fps=${fps},scale=${width}:-2:flags=lanczos[x];[x][1:v]paletteuse=dither=bayer:bayer_scale=3" \
    "$dest"
  rm -f "$palette"
}

bytes() {
  wc -c <"$1" | tr -d ' '
}

stage=$(mktemp -d -t kurabu-evidence-stage.XXXXXX)
wt=""
askpass=""

cleanup() {
  rm -rf "$stage"
  if [[ -n "$askpass" ]]; then
    rm -f "$askpass"
  fi
  if [[ -n "$wt" ]]; then
    git worktree remove --force "$wt" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

scan_tree "$evidence_dir" "source"

shopt -s nullglob
published=0
for src in "$evidence_dir"/*; do
  [[ -f "$src" ]] || continue
  base=$(basename -- "$src")
  lower=${base,,}
  case "$lower" in
    notes.txt | *.xml | *.txt | *.md)
      echo "excluding ${base}" >&2
      continue
      ;;
    *.png | *.jpg | *.jpeg | *.webp)
      ffmpeg -y -v error -i "$src" -vf "scale='min(720,iw)':-2" "$stage/$base"
      echo "png ${base} $(bytes "$stage/$base") bytes" >&2
      published=1
      ;;
    *.mp4)
      stem=${base%.*}
      gif="$stage/${stem}.gif"
      encode_gif "$src" "$gif" 480 10
      if [[ $(bytes "$gif") -gt $((6 * 1024 * 1024)) ]]; then
        echo "gif larger than 6MB; rebuilding at 360px and 8 fps" >&2
        encode_gif "$src" "$gif" 360 8
      fi
      if [[ $(bytes "$gif") -gt $((8 * 1024 * 1024)) ]]; then
        echo "gif still larger than 8MB: ${stem}.gif" >&2
        exit 1
      fi
      tmp_mp4=$(mktemp --suffix=.mp4)
      ffmpeg -y -v error -i "$src" -vf "scale='min(720,iw)':-2" \
        -c:v libx264 -crf 30 -preset fast -an -movflags +faststart \
        "$tmp_mp4"
      mv "$tmp_mp4" "$stage/${stem}.mp4"
      if [[ $(bytes "$stage/${stem}.mp4") -gt $((15 * 1024 * 1024)) ]]; then
        echo "reduced mp4 still larger than 15MB: ${stem}.mp4" >&2
        exit 1
      fi
      echo "gif ${stem}.gif $(bytes "$gif") bytes" >&2
      echo "mp4 ${stem}.mp4 $(bytes "$stage/${stem}.mp4") bytes" >&2
      published=1
      ;;
    *)
      echo "excluding ${base}" >&2
      ;;
  esac
done
shopt -u nullglob

if [[ "$published" -ne 1 ]]; then
  echo "no png, jpg, webp, or mp4 evidence to publish" >&2
  exit 1
fi

scan_tree "$stage" "staged"

remote_url=$(git remote get-url origin)
remote_path=${remote_url%.git}
remote_path=${remote_path#https://github.com/}
remote_path=${remote_path#git@github.com:}
if [[ ! "$remote_path" =~ ^[^/]+/[^/]+$ ]]; then
  echo "cannot parse origin as a GitHub owner/repo" >&2
  exit 1
fi

wt=$(mktemp -d -t kurabu-pr-evidence.XXXXXX)
rmdir "$wt"

if git ls-remote --exit-code --heads origin pr-evidence >/dev/null 2>&1; then
  git fetch --quiet origin pr-evidence
  git worktree add --detach "$wt" origin/pr-evidence >&2
  if git worktree list --porcelain | grep -q '^branch refs/heads/pr-evidence$'; then
    echo "pr-evidence is already checked out in another worktree" >&2
    exit 1
  fi
  git -C "$wt" switch -C pr-evidence >&2
else
  if git show-ref --verify --quiet refs/heads/pr-evidence; then
    echo "local pr-evidence exists but origin/pr-evidence does not; refusing to replace it" >&2
    exit 1
  fi
  git worktree add --detach "$wt" HEAD >&2
  git -C "$wt" checkout --orphan pr-evidence >&2
  git -C "$wt" rm -rf --ignore-unmatch . >/dev/null
  leftover=$(git -C "$wt" ls-files | wc -l)
  if [[ "$leftover" -ne 0 ]]; then
    echo "orphan index still has ${leftover} files; refusing to publish" >&2
    exit 1
  fi
fi

if [[ -d "$wt/$slug" ]] && find "$wt/$slug" -type f | grep -q .; then
  echo "slug already exists on pr-evidence: $slug" >&2
  exit 1
fi

mkdir -p "$wt/$slug"
cp -a "$stage"/. "$wt/$slug"/
if [[ ! -f "$wt/.gitattributes" ]]; then
  printf '* -text\n' >"$wt/.gitattributes"
fi

git -C "$wt" add -- .gitattributes "$slug"
git -C "$wt" commit -m "Publish PR evidence for ${slug}." >&2

if [[ $(git rev-parse HEAD) != "$parent_head" || $(git rev-parse --abbrev-ref HEAD) != "$parent_branch" ]]; then
  echo "refusing to push: the current worktree moved" >&2
  exit 1
fi

# The temporary worktree has no mise.local.toml, so a push started there
# cannot see the repo-root token. Load it here, without printing it, and
# push the ref from this checkout.
if [[ -z "${GH_TOKEN:-}" ]]; then
  if ! command -v mise >/dev/null 2>&1; then
    echo "GH_TOKEN is unset and mise is not available" >&2
    exit 1
  fi
  GH_TOKEN=$(mise exec -- bash -c 'printf %s "${GH_TOKEN:-}"')
  if [[ -z "$GH_TOKEN" ]]; then
    echo "GH_TOKEN is unset and mise did not provide one from the repo root" >&2
    exit 1
  fi
  export GH_TOKEN
fi

askpass=$(mktemp)
cat >"$askpass" <<'EOF'
#!/bin/sh
case "$1" in
  *[Uu]sername*) printf '%s\n' x-access-token ;;
  *) printf '%s\n' "${GH_TOKEN:-}" ;;
esac
EOF
chmod 700 "$askpass"

login=$(gh api user --jq .login)
if [[ -z "$login" ]]; then
  echo "could not resolve the GitHub user for the push" >&2
  exit 1
fi
echo "pushing pr-evidence as ${login}" >&2
# Never force-push. When the remote branch exists, require it to be an
# ancestor of this commit so the update is a fast-forward.
if git ls-remote --exit-code --heads origin pr-evidence >/dev/null 2>&1; then
  git fetch --quiet origin pr-evidence
  if ! git merge-base --is-ancestor origin/pr-evidence refs/heads/pr-evidence; then
    echo "refusing to push: not a fast-forward of origin/pr-evidence" >&2
    exit 1
  fi
fi
# Command-line credential config only. An empty helper clears inherited
# helpers so a stored GitHub username cannot turn the push into a password
# prompt. GIT_ASKPASS reads GH_TOKEN from the environment and is not written
# into the askpass file. This does not change git config.
GIT_ASKPASS=$askpass \
  git \
  -c credential.helper= \
  -c 'credential.helper=!gh auth git-credential' \
  -c credential.https://github.com.username=x-access-token \
  push origin refs/heads/pr-evidence:refs/heads/pr-evidence >&2

sha=$(git -C "$wt" rev-parse HEAD)
echo "pr-evidence ${sha}" >&2

raw="https://raw.githubusercontent.com/${remote_path}/${sha}/${slug}"
while IFS= read -r -d '' file; do
  name=$(basename -- "$file")
  case "${name,,}" in
    *.png | *.jpg | *.jpeg | *.webp | *.gif)
      echo "![${name%.*}](${raw}/${name})"
      ;;
  esac
done < <(find "$stage" -maxdepth 1 -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' -o -iname '*.gif' \) -print0 | sort -z)

while IFS= read -r -d '' file; do
  name=$(basename -- "$file")
  echo "[${name}](${raw}/${name})"
done < <(find "$stage" -maxdepth 1 -type f -iname '*.mp4' -print0 | sort -z)
