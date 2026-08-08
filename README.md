# SQS Notify Orb

[![CircleCI Build Status](https://circleci.com/gh/circleci-orbs-mamono210/sqs-notify.svg?style=shield)](https://circleci.com/gh/circleci-orbs-mamono210/sqs-notify) [![CircleCI Orb Version](https://badges.circleci.com/orbs/orbss/sqs-notify.svg)](https://circleci.com/orbs/registry/orb/orbss/sqs-notify) [![GitHub License](https://img.shields.io/badge/license-MIT-lightgrey.svg)](https://github.com/circleci-orbs-mamono210/sqs-notify/blob/main/LICENSE)

A CircleCI Orb for sending job results to [Amazon SQS](https://aws.amazon.com/sqs/). An SQS-triggered Lambda function can then format the message and deliver it to Slack or anywhere else.

This Orb provides:

* A command for sending a result unconditionally
* A command for sending a result only when the job has failed
* A configurable executor that already provides the AWS CLI and jq
* A structured JSON message body built from the CircleCI environment
* Consumer-specific fields merged into the message body
* FIFO queue support with a generated deduplication ID
* A choice between failing the job on an undelivered notification and ignoring it

## Orb Registry

The published Orb, parameter reference and generated examples are available in the CircleCI Orb Registry:

https://circleci.com/developer/orbs/orb/orbss/sqs-notify

## Quick Start

Put the queue URL in a project or context environment variable named `SQS_QUEUE_URL`, then add the failure notification after the steps that should be reported.

```yaml
version: 2.1

orbs:
  aws-cli: circleci/aws-cli@5
  sqs-notify: orbss/sqs-notify@0.0.1

jobs:
  lint:
    docker:
      - image: cimg/python:3.13
    steps:
      - checkout
      - aws-cli/setup:
          role_arn: ${AWS_ROLE_ARN}
          region: ap-northeast-1
      - run:
          name: Run yamllint
          command: yamllint .
      - sqs-notify/notify-failure:
          component: yamllint
          aws-region: ap-northeast-1

workflows:
  ci:
    jobs:
      - lint:
          context: aws-oidc
```

`notify-failure` carries `when: on_fail`, so it is skipped entirely when the job passes and costs nothing there.

## Requirements

The AWS CLI and `jq` have to be available in the job, and credentials have to be configured before the notification step. OIDC through `circleci/aws-cli` is the recommended way to do that, because it avoids storing long-lived keys as environment variables.

The IAM role needs `sqs:SendMessage` on the target queue:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": "sqs:SendMessage",
      "Resource": "arn:aws:sqs:ap-northeast-1:123456789012:circleci-notifications"
    }
  ]
}
```

## Using the Default Executor

`sqs-notify/default` uses a CircleCI AWS convenience image, which already carries both the AWS CLI and `jq`, so no installation step is needed.

```yaml
version: 2.1

orbs:
  sqs-notify: orbss/sqs-notify@0.0.1

jobs:
  test:
    executor: sqs-notify/default
    steps:
      - checkout
      - run:
          name: Run tests
          command: pytest
      - sqs-notify/notify-failure:
          component: pytest
      - sqs-notify/notify:
          status: success
          component: pytest

workflows:
  test:
    jobs:
      - test:
          context: aws-oidc
```

The success notification never runs when an earlier step has failed, and the failure notification is skipped when the job passes, so exactly one message reaches the queue.

## Message Body

The Orb sends a single JSON object. Every field is always present, and a field whose source is unavailable is sent as an empty string rather than omitted, so a consumer can read it without a null check.

| Field             | Source                                                  |
| ----------------- | ------------------------------------------------------- |
| `schema_version`  | Fixed at `1` for this release                           |
| `source`          | Fixed at `circleci`                                     |
| `status`          | The `status` parameter, or `failed` for `notify-failure` |
| `component`       | The `component` parameter                               |
| `project_slug`    | `CIRCLE_PROJECT_USERNAME` and `CIRCLE_PROJECT_REPONAME` |
| `repository`      | `CIRCLE_PROJECT_REPONAME`                               |
| `organization_id` | `CIRCLE_ORGANIZATION_ID`                                |
| `project_id`      | `CIRCLE_PROJECT_ID`                                     |
| `job`             | `CIRCLE_JOB`                                            |
| `branch`          | `CIRCLE_BRANCH`                                         |
| `tag`             | `CIRCLE_TAG`                                            |
| `revision`        | `CIRCLE_SHA1`                                           |
| `build_url`       | `CIRCLE_BUILD_URL`                                      |
| `workflow_id`     | `CIRCLE_WORKFLOW_ID`                                    |
| `workflow_job_id` | `CIRCLE_WORKFLOW_JOB_ID`                                |
| `pipeline_id`     | `CIRCLE_PIPELINE_ID`                                    |
| `pipeline_number` | The `pipeline-number` parameter                         |
| `build_number`    | `CIRCLE_BUILD_NUM`                                      |

`CIRCLE_PROJECT_USERNAME` and `CIRCLE_PROJECT_REPONAME` are only populated on the GitHub OAuth and Bitbucket Cloud integrations. On GitHub App, GitLab and Bitbucket Data Center projects they are empty, which is why `organization_id` and `project_id` are included as well. Prefer those two when the consumer has to identify the project reliably.

`pipeline_number` comes from a parameter rather than the environment, because pipeline values are out of scope inside an orb and CircleCI publishes no matching environment variable. Pass it from the calling configuration when the field is needed:

```yaml
- sqs-notify/notify-failure:
    component: pytest
    pipeline-number: << pipeline.number >>
```

The message body is built with `jq`, so a value containing quotes or newlines cannot break the JSON.

## Adding Consumer-Specific Fields

`additional-json` is merged into the message body, which is the place for anything the consumer needs and CircleCI does not provide:

```yaml
- sqs-notify/notify-failure:
    component: pytest
    additional-json: '{"slack_channel":"ci-alerts","severity":"high"}'
```

The merge is shallow and the additional object wins, so a key of the same name replaces a generated field. That is deliberate, and it is how a value such as `component` can be overridden for one step.

A value that is not a JSON object, including a valid JSON array, number or string, always fails the step. Notifications are usually the last thing anyone looks at, so a silent fallback would keep the queue quiet without anyone noticing.

## FIFO Queues

A standard queue needs no extra parameters. A FIFO queue needs a message group, and Amazon SQS rejects the argument on a standard queue, so `message-group-id` is empty by default:

```yaml
- sqs-notify/notify-failure:
    component: pytest
    message-group-id: slack-ci-notifications
```

Messages within one group are delivered in order. Use a single group when the consumer relies on ordering, and one group per project or per branch when parallel notifications should not queue behind each other.

`deduplication-id` defaults to the CircleCI workflow job ID and the status. A rerun of a job gets a new job ID, so it is reported rather than swallowed by the five minute deduplication interval, while a retried step within one job is not reported twice.

Set the parameter only when the consumer needs a specific value. It requires `message-group-id`: Amazon SQS accepts a deduplication ID on a FIFO queue only, so the Orb fails the step rather than letting the value be discarded silently.

## Failure Handling

`fail-on-error` defaults to `false`, so a notification that cannot be delivered does not turn a passing job red. The failure is still printed to the job log.

Set it to `true` when an undelivered notification is itself a problem worth failing on, for example when the queue is the only record of the run:

```yaml
- sqs-notify/notify:
    status: success
    component: pytest
    fail-on-error: true
```

The parameter covers the SQS request and the environment it needs, so it applies to:

* a failing `aws sqs send-message` call
* a missing AWS CLI or `jq`
* an empty queue URL environment variable

It does not apply to a mistake in the step itself, which always fails regardless:

* an `additional-json` value that is not a JSON object
* a `deduplication-id` without a `message-group-id`

A configuration mistake never fixes itself and would keep the queue silent for every later build, so failing loudly at the first run is the safer default.

## Commands

### `sqs-notify/notify`

Sends a message unconditionally. Use it for success notifications, or after a step that reports the outcome.

| Parameter          | Type          | Default         | Description                                                              |
| ------------------ | ------------- | --------------- | ------------------------------------------------------------------------ |
| `additional-json`  | string        | `{}`            | JSON object merged into the message body                                 |
| `aws-profile`      | string        | `""`            | AWS CLI profile name, passed as `--profile`                              |
| `aws-region`       | string        | `""`            | AWS region, passed as `--region`                                         |
| `component`        | string        | `""`            | Name of the check that produced the result                               |
| `deduplication-id` | string        | `""`            | MessageDeduplicationId for FIFO queues; requires `message-group-id`      |
| `fail-on-error`    | boolean       | `false`         | Fail the step when the message cannot be delivered                       |
| `message-group-id` | string        | `""`            | MessageGroupId for FIFO queues; leave empty for standard queues          |
| `pipeline-number`  | string        | `""`            | Value for the `pipeline_number` field                                    |
| `queue-url`        | env_var_name  | `SQS_QUEUE_URL` | Name of the environment variable holding the queue URL                   |
| `status`           | enum          | `success`       | Value for the `status` field: `success`, `failed` or `canceled`          |

### `sqs-notify/notify-failure`

Sends a message only when an earlier step of the job has failed. The step carries `when: on_fail`, so it is skipped on a passing job.

It takes the same parameters as `sqs-notify/notify` except `status`, which is always `failed`.

## Executor

### `sqs-notify/default`

A configurable CircleCI executor whose image already provides the AWS CLI and `jq`.

| Parameter        | Type   | Default           | Description                       |
| ---------------- | ------ | ----------------- | --------------------------------- |
| `image`          | string | `cimg/aws:2026.07` | Docker image used by the executor |
| `resource_class` | enum   | `small`           | CircleCI resource class           |

Supported resource classes are `small`, `medium`, `medium+` and `large`. Sending one message is not a demanding job, so the default is usually enough.

```yaml
executor:
  name: sqs-notify/default
  image: cimg/aws:2026.07
  resource_class: medium
```

A replacement image has to provide both the AWS CLI and `jq`. The commands also work on any other executor that provides them, which is the usual case when the notification is added to a job that already does the real work.

## Changelog

Release history and notable changes are recorded in [CHANGELOG.md](https://github.com/circleci-orbs-mamono210/sqs-notify/blob/main/CHANGELOG.md).

## Development

The Orb source is stored under `src/` in unpacked Orb format.

The CircleCI pipeline performs:

* Orb linting
* Orb packing
* Orb review
* ShellCheck
* Integration tests
* Production publishing from semantic version tags

The tests replace the AWS CLI with the mock in `tests/`, so they assert on the request the Orb built without needing credentials or a real queue. See [tests/README.md](https://github.com/circleci-orbs-mamono210/sqs-notify/blob/main/tests/README.md).

The Orb slug has to exist in the registry before the first publish:

```console
circleci orb create orbss/sqs-notify --no-prompt
```

Production releases use Semantic Versioning tags:

```console
v0.0.1
```

The `v0.0.1` tag publishes Orb version `0.0.1`.

Until version 1.0.0 the public API may still change between releases. From 1.0.0 onwards, backward-compatible fixes are released as patch versions, backward-compatible features as minor versions, and incompatible API changes as major versions.

## License

This project is released under the [MIT License](https://github.com/circleci-orbs-mamono210/sqs-notify/blob/main/LICENSE).
