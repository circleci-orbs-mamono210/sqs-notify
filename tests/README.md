# Test fixtures

Fixtures used by `.circleci/test-deploy.yml`.

## `mock-aws.sh`

Installed as `aws` in front of `PATH` by the `install-mock-aws` command.
Sending a real message would need credentials and a real queue, so the tests
assert on the request the Orb built instead.

The mock writes:

- `/tmp/aws-arguments`, one argument per line. Keeping the arguments
  separated is what lets an assertion match a whole argument with
  `grep -qxF`. A flattened command line would match `sqs` inside the queue
  URL, and `--region` inside `--message-group-id` is the same trap.
- `/tmp/aws-message-body.json`, the value that followed `--message-body`, so
  the tests can query the message with `jq` rather than grepping through
  escaped JSON.

Three environment variables change its behaviour:

- `MOCK_AWS_EXIT_CODE` makes the mock fail, which is how the `fail-on-error`
  tests distinguish a tolerated delivery failure from a fatal one.
- `MOCK_AWS_ARGUMENTS_FILE` and `MOCK_AWS_MESSAGE_BODY_FILE` redirect the
  output. `install-mock-aws` uses them for its smoke test and then removes
  the default files, because a leftover file from an earlier step would let
  a later assertion pass even if the Orb never ran.

## Things worth knowing before editing the tests

`notify-failure` cannot be exercised end to end. Reaching a `when: on_fail`
step means failing the job, and a job that has failed one step stays failed
no matter what the later steps do, so such a test job could never be green
and would block publishing. `command-tests` checks the `when: on_fail`
wiring in the source instead, and the message content is covered through
`notify` with `status: failed`.

`error-handling-tests` invokes `src/scripts/send-message.sh` directly rather
than through the Orb command, because most of its cases assert that the
script *fails*, and a failing step would fail the job. Running the script
inside an `if` keeps the expected failure contained. Those cases need the
whole `PARAM_*` set, which is what `write-script-defaults` writes.

In the missing-AWS-CLI case the interpreter is called as `/bin/bash`. An
inline `PATH=... bash` assignment also applies to the lookup of `bash`
itself, so the relative form would fail for the wrong reason.

`parameter-tests` uses a queue URL ending in `.fifo` and `command-tests` one
that does not. The mock never inspects the URL, so this is only there to keep
each job internally consistent with the arguments it asserts on.
