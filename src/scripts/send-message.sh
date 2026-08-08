#!/usr/bin/env bash
set -euo pipefail

# A delivery problem is something the pipeline author cannot fix from the
# configuration, so 'fail-on-error' decides whether it stops the job.
fail_or_continue() {
  local exit_code="$1"
  local message="$2"

  printf '%s\n' "$message" >&2

  if [ "$PARAM_FAIL_ON_ERROR" = 'true' ]; then
    exit "$exit_code"
  fi

  exit 0
}

# A configuration mistake never fixes itself and would silently disable
# notifications for every later build, so it always stops the job.
# 'fail-on-error' covers the SQS request, not the parameters of the step.
fail_always() {
  local exit_code="$1"
  local message="$2"

  printf '%s\n' "$message" >&2
  exit "$exit_code"
}

if [ -z "$PARAM_MESSAGE_GROUP_ID" ] && [ -n "$PARAM_DEDUPLICATION_ID" ]; then
  fail_always 2 \
    "deduplication-id requires message-group-id. Amazon SQS only accepts a deduplication ID on a FIFO queue, so the value would be discarded."
fi

if ! command -v aws >/dev/null 2>&1; then
  fail_or_continue 127 'AWS CLI is required but was not found.'
fi

if ! command -v jq >/dev/null 2>&1; then
  fail_or_continue 127 'jq is required but was not found.'
fi

queue_url="${!PARAM_QUEUE_URL_ENV:-}"

if [ -z "$queue_url" ]; then
  fail_or_continue 2 "The ${PARAM_QUEUE_URL_ENV} environment variable is empty."
fi

if ! additional_json="$(
  printf '%s' "$PARAM_ADDITIONAL_JSON" |
    jq -ce 'if type == "object" then . else error("additional-json must be a JSON object") end'
)"; then
  fail_always 2 'additional-json must contain a valid JSON object.'
fi

message_body="$(
  jq -cn \
    --arg schema_version '1' \
    --arg source 'circleci' \
    --arg status "$PARAM_STATUS" \
    --arg component "$PARAM_COMPONENT" \
    --arg project_slug "${CIRCLE_PROJECT_USERNAME:-}/${CIRCLE_PROJECT_REPONAME:-}" \
    --arg repository "${CIRCLE_PROJECT_REPONAME:-}" \
    --arg organization_id "${CIRCLE_ORGANIZATION_ID:-}" \
    --arg project_id "${CIRCLE_PROJECT_ID:-}" \
    --arg job "${CIRCLE_JOB:-}" \
    --arg branch "${CIRCLE_BRANCH:-}" \
    --arg tag "${CIRCLE_TAG:-}" \
    --arg revision "${CIRCLE_SHA1:-}" \
    --arg build_url "${CIRCLE_BUILD_URL:-}" \
    --arg workflow_id "${CIRCLE_WORKFLOW_ID:-}" \
    --arg workflow_job_id "${CIRCLE_WORKFLOW_JOB_ID:-}" \
    --arg pipeline_id "${CIRCLE_PIPELINE_ID:-}" \
    --arg pipeline_number "$PARAM_PIPELINE_NUMBER" \
    --arg build_number "${CIRCLE_BUILD_NUM:-}" \
    --argjson additional "$additional_json" \
    '{
      schema_version: $schema_version,
      source: $source,
      status: $status,
      component: $component,
      project_slug: $project_slug,
      repository: $repository,
      organization_id: $organization_id,
      project_id: $project_id,
      job: $job,
      branch: $branch,
      tag: $tag,
      revision: $revision,
      build_url: $build_url,
      workflow_id: $workflow_id,
      workflow_job_id: $workflow_job_id,
      pipeline_id: $pipeline_id,
      pipeline_number: $pipeline_number,
      build_number: $build_number
    } + $additional'
)"

aws_command=(
  aws sqs send-message
  --queue-url "$queue_url"
  --message-body "$message_body"
)

if [ -n "$PARAM_AWS_REGION" ]; then
  aws_command+=(--region "$PARAM_AWS_REGION")
fi

if [ -n "$PARAM_AWS_PROFILE" ]; then
  aws_command+=(--profile "$PARAM_AWS_PROFILE")
fi

if [ -n "$PARAM_MESSAGE_GROUP_ID" ]; then
  deduplication_id="$PARAM_DEDUPLICATION_ID"

  if [ -z "$deduplication_id" ]; then
    deduplication_id="${CIRCLE_WORKFLOW_JOB_ID:-${CIRCLE_BUILD_NUM:-unknown}}-${PARAM_STATUS}"
  fi

  aws_command+=(
    --message-group-id "$PARAM_MESSAGE_GROUP_ID"
    --message-deduplication-id "$deduplication_id"
  )
fi

if ! "${aws_command[@]}"; then
  fail_or_continue 1 'Failed to send the CircleCI notification to Amazon SQS.'
fi
