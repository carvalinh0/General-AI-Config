# shellcheck shell=bash disable=SC2034
# The only file under .gate/ that is meant to differ between projects.
# Every *_PATHS value is an extended regex over repository paths; empty matches
# nothing.

# Base branch to compare with. Empty: origin's default branch.
BASE_BRANCH=""

# The checks CI would run. Use `area REGEX` to run them only when those paths
# changed, `step` to title them and `need` for required tools. A failing command
# stops the review. Until configured, the review fails on purpose.
checks() {
  echo "No checks configured: edit checks() in .gate/config.sh" >&2
  return 1
  # if area '^src/'; then
  #   need npm
  #   step "Lint and tests"
  #   npm run lint
  #   npm test
  # fi
}

# Optional: override cleanup() if checks() starts containers or background
# processes that must be stopped on exit (even on failure).

# Extra files that decide what gets checked, beyond the built-in list in
# test-guard.sh (linter, type checker, test runner configs, ...).
GATE_PATHS=""

# Fast path: non-code files (copy, locales) that never count against
# FAST_MAX_LINES, and low-risk code (screens, styles). Documentation and tests
# always qualify.
NON_CODE_PATHS=""
LOW_RISK_PATHS=""
FAST_MAX_LINES=40
# A file holding any of these gets the full gate (case-insensitive).
DANGEROUS_CALLS='innerHTML|dangerouslySetInnerHTML|eval\(|exec\(|launchUrl|location\.|window\.open|document\.cookie|(local|session)Storage|subprocess|child_process|os\.(system|popen)|shell_exec|getRuntime\(\)|pickle\.loads?|yaml\.(unsafe_)?load\(|\bunsafe\b|\.raw\(|raw_?sql'

# Above this many changed lines the script asks for reviewers split by area.
REVIEW_SPLIT_LINES=1500

# Reviewer routing, REVIEW.md section 3. Adapt to this project's layout; set an
# area to "" if it does not apply here.
CODE_PATHS='\.(go|rs|py|rb|php|java|kt|swift|dart|cs|c|cc|cpp|h|[cm]?[jt]sx?|vue|svelte|sh|sql|wgsl|glsl|hlsl|metal|zig|exs?|lua|scala)$'
SECURITY_PATHS='auth|session|token|passw|secret|login|account|permission|middleware|ratelimit|cors|upload|shar(ing|e([^d]|$))|redact|telemetry|admin|delete'
DATA_PATHS='migration|schema|repositor|queries|database|outbox|queue|worker|cache|\.sql$'
CONTRACT_PATHS='cli|cmd|public|export|sdk|api|handler|controller|route|openapi|swagger|\.proto$|graphql|model|dto'
DELIVERY_PATHS='^\.github/|Dockerfile|compose.*\.ya?ml$|Makefile$|\.tf$|(^|/)(config|deploy|infra)/|\.env\.example$|(go\.(mod|sum)|package\.json|package-lock\.json|pnpm-lock\.yaml|yarn\.lock|bun\.lock|Cargo\.(toml|lock)|pubspec\.(yaml|lock)|requirements.*\.txt|pyproject\.toml|uv\.lock|poetry\.lock|Gemfile(\.lock)?|pom\.xml|build\.gradle(\.kts)?)$'
UI_PATHS='(^|/)(components?|widgets?|screens?|pages?|views?|layouts?|themes?|ui)/|_(page|screen|widget|view|sheet|modal)\.|\.(css|scss|sass|less|html|vue|svelte|[jt]sx)$'
