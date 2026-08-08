# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.0.1] - 2026-08-08

Initial release of the sqs-notify CircleCI Orb.

### Added

* Added the `sqs-notify/notify` command for sending a CircleCI job result message to Amazon SQS.
* Added the `sqs-notify/notify-failure` command, which carries `when: on_fail` and is therefore skipped entirely on a passing job.
* Added the configurable `sqs-notify/default` executor, whose image already provides the AWS CLI and jq.
* Added `queue-url` for reading the queue URL from a project or context environment variable instead of the configuration file.
* Added `component` for naming the check that produced the result, so a consumer can route the message.
* Added `status` for reporting `success`, `failed` or `canceled` from the unconditional command.
* Added `aws-region` and `aws-profile` for jobs that need an explicit region or a named profile.
* Added `message-group-id` and `deduplication-id` for FIFO queues, with a deduplication ID generated from the CircleCI job ID and the status when none is given.
* Added `additional-json` for merging consumer-specific fields into the message body.
* Added `pipeline-number`, because pipeline values are out of scope inside an orb and cannot be read from the environment.
* Added `fail-on-error` for pipelines where an undelivered notification should stop the job.
* Added `organization_id` and `project_id` to the message body, so a consumer can identify the project on VCS integrations where `CIRCLE_PROJECT_USERNAME` and `CIRCLE_PROJECT_REPONAME` are not populated.
* Added examples for failure-only notifications, reporting both outcomes and FIFO queues.
* Added integration tests covering the commands, the parameters, the executor resource classes and every error path.
* Added a committed mock AWS CLI under `tests/`, so the tests assert on the request the orb built rather than on a real queue.
* Added Orb linting, packing, review and ShellCheck to the development pipeline.
* Added production publishing from Semantic Versioning tags.

### Changed

* Configuration mistakes always fail the step, regardless of `fail-on-error`. That parameter covers the SQS request, and a malformed parameter would otherwise disable notifications silently for every later build.
* The message body is generated with `jq`, so a value containing quotes or newlines cannot break the JSON.

### Fixed

* Prevented `deduplication-id` from being accepted without `message-group-id`. Amazon SQS only accepts a deduplication ID on a FIFO queue, so the value would have been discarded silently.

[Unreleased]: https://github.com/circleci-orbs-mamono210/sqs-notify/compare/v0.0.1...HEAD
[0.0.1]: https://github.com/circleci-orbs-mamono210/sqs-notify/releases/tag/v0.0.1
