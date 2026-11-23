#!/usr/bin/env bash
set -euo pipefail

# Print the ML API Dockerfile with runtime settings from the Compose service.
# Requires Docker Compose and jq; redirect stdout to save the result.
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"

settings="$(
  docker compose -f "$root/docker-compose.yml" config --format json ml_api |
    jq -er '
      .services.ml_api as $service
      | if ($service.environment | type) != "object" then
          error("ml_api.environment must be a mapping")
        elif ($service.command | type) != "array" or ($service.command | length) == 0 then
          error("ml_api.command must be a non-empty command")
        elif ($service.healthcheck.test | type) != "array" then
          error("ml_api.healthcheck.test must be a command")
        else
          [
            ($service.environment | to_entries[] |
              if (.key | test("^[A-Za-z_][A-Za-z0-9_]*$") | not) or
                 (.value | type != "string") or (.value | test("[\u0000-\u001f\u007f]")) then
                error("unsupported environment entry: " + .key)
              else
                "ENV " + .key + "=" + (.value | @json | gsub("\\$"; "\\$"))
              end),
            ("CMD " + ($service.command | @json)),
            ($service.healthcheck as $health
              | "HEALTHCHECK" +
                (["interval", "timeout", "start_period", "start_interval", "retries"] |
                  map(. as $key | select($health[$key] != null) |
                    " --" + ($key | gsub("_"; "-")) + "=" + ($health[$key] | tostring)) | join("")) +
                (if $health.test[0] == "CMD" and ($health.test | length) > 1 then
                   " CMD " + ($health.test[1:] | @json)
                 elif $health.test[0] == "CMD-SHELL" and ($health.test | length) == 2 and
                      ($health.test[1] | type == "string" and (test("[\r\n]") | not)) then
                   " CMD " + $health.test[1]
                 else
                   error("unsupported ml_api.healthcheck.test")
                 end))
          ] | join("\n")
        end
    '
)"

cat -- "$root/ml_api/Dockerfile"
printf '\n%s\n' "$settings"
