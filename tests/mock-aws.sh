#!/usr/bin/env bash
# Stand-in for the AWS CLI, installed as 'aws' by .circleci/test-deploy.yml.
#
# Sending a real message would need credentials and a real queue, so the
# tests replace the CLI instead and assert on the request the orb built.
set -euo pipefail

: "${MOCK_AWS_ARGUMENTS_FILE:=/tmp/aws-arguments}"
: "${MOCK_AWS_MESSAGE_BODY_FILE:=/tmp/aws-message-body.json}"
: "${MOCK_AWS_EXIT_CODE:=0}"

# One argument per line, so an assertion can match a whole argument rather
# than a substring of the flattened command line.
printf '%s\n' "$@" > "$MOCK_AWS_ARGUMENTS_FILE"

# Split out the value of --message-body, so the tests can query the message
# with jq instead of grepping through escaped JSON.
rm -f "$MOCK_AWS_MESSAGE_BODY_FILE"

previous_argument=''
for argument in "$@"; do
  if [ "$previous_argument" = '--message-body' ]; then
    printf '%s' "$argument" > "$MOCK_AWS_MESSAGE_BODY_FILE"
    break
  fi

  previous_argument="$argument"
done

if [ "$MOCK_AWS_EXIT_CODE" != '0' ]; then
  printf 'mock aws: exiting with %s\n' "$MOCK_AWS_EXIT_CODE" >&2
  exit "$MOCK_AWS_EXIT_CODE"
fi

printf '%s\n' '{"MessageId":"mock-message-id"}'
