#!/usr/bin/env bash
set -euo pipefail

SLUG=""
BASE_BRANCH=""
SKIP_TESTS=false
SKIP_COLLISION_CHECK=false
FAIL_ON_COLLISION=false
REPO_PATHS=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo|-r)
      IFS=',' read -ra _parts <<< "$2"
      for _p in "${_parts[@]}"; do
        [[ -n "$_p" ]] && REPO_PATHS+=("$_p")
      done
      shift 2
      ;;
    --base|-b)
      BASE_BRANCH="$2"
      shift 2
      ;;
    --skip-tests)
      SKIP_TESTS=true
      shift
      ;;
    --skip-collision-check)
      SKIP_COLLISION_CHECK=true
      shift
      ;;
    --fail-on-collision)
      FAIL_ON_COLLISION=true
      shift
      ;;
    -*)
      echo "Unknown option: $1" >&2
      echo "Usage: $0 <slug> [--repo <path> ...] [--base <branch>] [--skip-tests] [--skip-collision-check] [--fail-on-collision]" >&2
      exit 1
      ;;
    *)
      if [[ -z "$SLUG" ]]; then
        SLUG="$1"
      else
        echo "Unexpected argument: $1" >&2
        exit 1
      fi
      shift
      ;;
  esac
done

if [[ -z "$SLUG" ]]; then
  echo "Usage: $0 <slug> [--repo <path> ...] [--base <branch>] [--skip-tests]" >&2
  exit 1
fi

if [[ ${#REPO_PATHS[@]} -eq 0 ]]; then
  REPO_PATHS=(".")
fi

# Normalize slug (strip optional leading feat/ and validate)
CLEAN_SLUG="${SLUG#feat/}"
if [[ ! "$CLEAN_SLUG" =~ ^[a-zA-Z0-9._-]+$ ]]; then
  echo "ERROR: Invalid slug '$SLUG'. Use letters, digits, '.', '_', or '-'." >&2
  exit 1
fi
BRANCH_NAME="feat/$CLEAN_SLUG"

find_worktrunk() {
  for cmd in git-wt wt; do
    if command -v "$cmd" >/dev/null 2>&1; then
      command -v "$cmd"
      return 0
    fi
  done
  for p in "$HOME/.local/bin/git-wt" "$HOME/.local/bin/wt" "$HOME/.cargo/bin/wt" "/opt/homebrew/bin/wt"; do
    if [[ -x "$p" ]]; then
      echo "$p"
      return 0
    fi
  done
  return 1
}

get_worktree_path_for_branch() {
  local branch="$1"
  local current_path=""
  while IFS= read -r line; do
    if [[ "$line" == worktree\ * ]]; then
      current_path="${line#worktree }"
    elif [[ "$line" == "branch refs/heads/$branch" ]]; then
      echo "$current_path"
      return 0
    fi
  done < <(git worktree list --porcelain)
  return 1
}

find_competing_work() {
  local slug_token="$1"
  local target_branch="$2"
  local req_base="$3"
  local base_ref="HEAD"

  if [[ -n "$req_base" ]]; then
    base_ref="$req_base"
  else
    for cand in origin/main origin/master main master; do
      if git rev-parse --verify --quiet "$cand" >/dev/null 2>&1; then
        base_ref="$cand"
        break
      fi
    done
  fi

  # 1. Local read-only check: recent base commits mentioning slug
  while IFS= read -r hit; do
    [[ -n "$hit" ]] && echo "Recent commit on ${base_ref}: ${hit}"
  done < <(git log -n 15 --fixed-strings -i --grep="$slug_token" --oneline "$base_ref" 2>/dev/null | head -n 3 || true)

  # 2. Optional read-only forge check (only when origin matches a known forge and CLI is installed)
  local remote_url=""
  remote_url="$(git remote get-url origin 2>/dev/null || true)"
  if [[ -n "$remote_url" ]]; then
    if printf '%s' "$remote_url" | grep -Eiq 'github\.com' && command -v gh >/dev/null 2>&1; then
      while IFS= read -r line; do
        [[ -n "$line" ]] && echo "Open GitHub PR: ${line}"
      done < <(gh pr list --state open --search "$slug_token" --limit 3 2>/dev/null | head -n 3 || true)
    elif printf '%s' "$remote_url" | grep -Eiq '(gitlab\.com|gitlab\.)' && command -v glab >/dev/null 2>&1; then
      while IFS= read -r line; do
        [[ -n "$line" ]] && echo "Open GitLab MR: ${line}"
      done < <(glab mr list --search "$slug_token" --per-page 3 2>/dev/null | grep -E '^![0-9]+' | head -n 3 || true)
    elif printf '%s' "$remote_url" | grep -Eiq '(dev\.azure\.com|visualstudio\.com)' && command -v az >/dev/null 2>&1; then
      while IFS= read -r line; do
        [[ -n "$line" ]] && echo "Open Azure PR: ${line}"
      done < <(az repos pr list --status active --source-branch "$target_branch" --query "[].{id:pullRequestId,title:title}" -o tsv 2>/dev/null | head -n 3 || true)
    fi
  fi
}

init_single_repo() {
  local target_repo="$1"

  if [[ ! -d "$target_repo" ]]; then
    echo "ERROR: Repository path not found: '$target_repo'" >&2
    return 1
  fi

  (
    cd "$target_repo"

    if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
      echo "ERROR: '$target_repo' is not a Git repository. Pass --repo <path> for multi-repo workspaces." >&2
      exit 1
    fi

    local repo_top repo_name git_dir git_common superproject current_branch
    repo_top="$(git rev-parse --show-toplevel)"
    repo_name="$(basename "$repo_top")"

    # Step 0: Detect if already inside a linked worktree (excluding git submodules)
    git_dir="$(cd "$(git rev-parse --git-dir)" && pwd -P)"
    git_common="$(cd "$(git rev-parse --git-common-dir)" && pwd -P)"
    superproject="$(git rev-parse --show-superproject-working-tree 2>/dev/null || true)"
    current_branch="$(git branch --show-current 2>/dev/null || true)"
    local is_linked_worktree=false
    local worktree_base_root="$repo_top"
    if [[ "$git_dir" != "$git_common" && -z "$superproject" ]]; then
      is_linked_worktree=true
      worktree_base_root="$(dirname "$git_common")"
    fi

    local worktree_path="" method="" existing_path="" wt_bin=""
    local reported_branch="$BRANCH_NAME"
    local collision_status="SKIPPED (existing/tracked branch)"
    local collision_lines=""
    if [[ "$SKIP_COLLISION_CHECK" == true ]]; then
      collision_status="SKIPPED (--skip-collision-check)"
    fi

    if [[ "$is_linked_worktree" == true && "$current_branch" == "$BRANCH_NAME" ]]; then
      worktree_path="$repo_top"
      method="Existing worktree"
    elif [[ "$is_linked_worktree" == true && -z "$current_branch" ]]; then
      worktree_path="$repo_top"
      method="Existing worktree (detached HEAD, externally managed)"
      reported_branch="HEAD (detached; target $BRANCH_NAME)"
    elif existing_path="$(get_worktree_path_for_branch "$BRANCH_NAME")"; then
      worktree_path="$existing_path"
      method="Existing worktree"
    else
      local branch_exists=false
      local tracked_remote=false
      if git show-ref --verify --quiet "refs/heads/$BRANCH_NAME"; then
        branch_exists=true
      elif git remote get-url origin >/dev/null 2>&1; then
        git fetch --quiet origin "$BRANCH_NAME" >/dev/null 2>&1 || true
        if git show-ref --verify --quiet "refs/remotes/origin/$BRANCH_NAME"; then
          if git branch --track "$BRANCH_NAME" "refs/remotes/origin/$BRANCH_NAME" >/dev/null 2>&1; then
            branch_exists=true
            tracked_remote=true
          fi
        fi
      fi

      # Read-only competing work check before creating a brand-new branch
      if [[ "$SKIP_COLLISION_CHECK" == false && "$branch_exists" == false && "$tracked_remote" == false ]]; then
        collision_lines="$(find_competing_work "$CLEAN_SLUG" "$BRANCH_NAME" "$BASE_BRANCH" || true)"
        if [[ -n "$collision_lines" ]]; then
          local match_count first_match
          match_count="$(printf '%s\n' "$collision_lines" | wc -l | tr -d ' ')"
          first_match="$(printf '%s\n' "$collision_lines" | head -n 1)"
          collision_status="WARN (${match_count} match(es): ${first_match})"
          if [[ "$FAIL_ON_COLLISION" == true ]]; then
            echo "=== TSTACK COLLISION DETECTED ($repo_name) ===" >&2
            echo "Repo     : $repo_name" >&2
            echo "Slug     : $CLEAN_SLUG" >&2
            printf '%s\n' "$collision_lines" | sed 's/^/Match    : /' >&2
            echo "Action   : Verify/review existing work first, or omit --fail-on-collision / pass --skip-collision-check to override." >&2
            exit 2
          fi
        else
          collision_status="NONE"
        fi
      fi

      if wt_bin="$(find_worktrunk)"; then
        local wt_args=(switch)
        if [[ "$branch_exists" == false ]]; then
          wt_args+=(-c)
          if [[ -n "$BASE_BRANCH" ]]; then
            wt_args+=(--base "$BASE_BRANCH")
          fi
        fi
        wt_args+=("$BRANCH_NAME" --no-cd --yes)

        if ! "$wt_bin" "${wt_args[@]}" >/dev/null 2>&1; then
          echo "ERROR: Worktrunk failed in '$repo_name' for '$BRANCH_NAME'." >&2
          exit 1
        fi
        worktree_path="$(get_worktree_path_for_branch "$BRANCH_NAME" || true)"
        if [[ "$tracked_remote" == true ]]; then
          method="Worktrunk ($wt_bin, tracked origin/$BRANCH_NAME)"
        else
          method="Worktrunk ($wt_bin)"
        fi
      else
        # Fallback: standard git worktree under .worktrees/<slug>
        if ! git check-ignore -q .worktrees 2>/dev/null; then
          local exclude_file="$git_common/info/exclude"
          mkdir -p "$(dirname "$exclude_file")"
          if ! grep -Eq '^\.worktrees/?$' "$exclude_file" 2>/dev/null; then
            printf '\n.worktrees/\n' >> "$exclude_file"
          fi
        fi

        local target_path="$worktree_base_root/.worktrees/$CLEAN_SLUG"
        if [[ "$branch_exists" == true ]]; then
          git worktree add "$target_path" "$BRANCH_NAME" >/dev/null 2>&1
        elif [[ -n "$BASE_BRANCH" ]]; then
          git worktree add -b "$BRANCH_NAME" "$target_path" "$BASE_BRANCH" >/dev/null 2>&1
        else
          git worktree add -b "$BRANCH_NAME" "$target_path" >/dev/null 2>&1
        fi
        worktree_path="$(cd "$target_path" && pwd -P)"
        if [[ "$tracked_remote" == true ]]; then
          method="git worktree (fallback, tracked origin/$BRANCH_NAME)"
        else
          method="git worktree (fallback)"
        fi
      fi
    fi

    if [[ -z "$worktree_path" || ! -d "$worktree_path" ]]; then
      echo "ERROR: Could not resolve isolated worktree path in '$repo_name' for '$BRANCH_NAME'." >&2
      exit 1
    fi

    # Step 1: Run baseline tests inside the isolated worktree (compressed output)
    local baseline_status="SKIPPED (--skip-tests)"
    local baseline_exit=0
    local test_log=""

    if [[ "$SKIP_TESTS" == false ]]; then
      local test_cmd=()
      local runner_name=""

      if compgen -G "$worktree_path/*.sln" >/dev/null || compgen -G "$worktree_path/*.csproj" >/dev/null; then
        test_cmd=(dotnet test --nologo --verbosity quiet)
        runner_name="dotnet test"
      elif [[ -f "$worktree_path/package.json" ]]; then
        if grep -q '"test"' "$worktree_path/package.json" && ! grep -q 'no test specified' "$worktree_path/package.json"; then
          if [[ -f "$worktree_path/pnpm-lock.yaml" ]]; then
            test_cmd=(pnpm test); runner_name="pnpm test"
          elif [[ -f "$worktree_path/yarn.lock" ]]; then
            test_cmd=(yarn test); runner_name="yarn test"
          else
            test_cmd=(npm test); runner_name="npm test"
          fi
        fi
      elif [[ -f "$worktree_path/pyproject.toml" || -f "$worktree_path/pytest.ini" || -d "$worktree_path/tests" ]]; then
        if command -v pytest >/dev/null 2>&1; then
          test_cmd=(pytest -q); runner_name="pytest"
        fi
      elif [[ -f "$worktree_path/Cargo.toml" ]]; then
        test_cmd=(cargo test --quiet); runner_name="cargo test"
      elif [[ -f "$worktree_path/go.mod" ]]; then
        test_cmd=(go test ./...); runner_name="go test"
      fi

      if [[ ${#test_cmd[@]} -gt 0 ]]; then
        set +e
        test_log="$(cd "$worktree_path" && "${test_cmd[@]}" 2>&1)"
        baseline_exit=$?
        set -e
        if [[ $baseline_exit -eq 0 ]]; then
          baseline_status="PASS ($runner_name)"
        else
          baseline_status="FAIL ($runner_name, exit $baseline_exit)"
        fi
      else
        baseline_status="SKIPPED (no test suite detected)"
      fi
    fi

    echo "=== TSTACK WORKTREE READY ($repo_name) ==="
    echo "Repo     : $repo_name"
    echo "Branch   : $reported_branch"
    echo "Worktree : $worktree_path"
    echo "PlanFile : $worktree_path/docs/plans/$CLEAN_SLUG-plan.md"
    echo "Method   : $method"
    echo "Collision: $collision_status"
    echo "Baseline : $baseline_status"

    if [[ -n "$collision_lines" ]]; then
      echo "--- Competing Work Warning [$repo_name] ---"
      printf '%s\n' "$collision_lines" | sed 's/^/  /'
    fi

    if [[ $baseline_exit -ne 0 ]]; then
      echo "--- Baseline Failure Tail [$repo_name] (max 30 lines) ---"
      printf '%s\n' "$test_log" | tail -n 30
      exit $baseline_exit
    fi
  )
}

OVERALL_EXIT=0
for repo in "${REPO_PATHS[@]}"; do
  set +e
  init_single_repo "$repo"
  rc=$?
  set -e
  if [[ "$rc" -ne 0 ]]; then
    OVERALL_EXIT=$rc
  fi
done

exit $OVERALL_EXIT
