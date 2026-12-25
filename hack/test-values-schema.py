#!/usr/bin/env python3
"""Exercise charts/library/ksvc/values.schema.json in both directions.

CI previously only proved that the example values *pass* the schema. This test
also proves that the schema *rejects* invalid values, so a relaxed or broken
schema cannot silently accept consumer mistakes.

Run:
    python3 hack/test-values-schema.py
"""
from __future__ import annotations

import copy
import glob
import json
import sys
from pathlib import Path

import yaml
from jsonschema import Draft202012Validator

ROOT = Path(__file__).resolve().parent.parent
SCHEMA_PATH = ROOT / "charts" / "library" / "ksvc" / "values.schema.json"
CHART_DEFAULTS = ROOT / "charts" / "library" / "ksvc" / "values.yaml"
EXAMPLE_GLOB = str(ROOT / "examples" / "*" / "values.yaml")


def load_yaml(path: str | Path) -> dict:
    with open(path, encoding="utf-8") as handle:
        data = yaml.safe_load(handle)
    if not isinstance(data, dict):
        raise ValueError(f"{path}: expected a YAML mapping, got {type(data).__name__}")
    return data


BASE_VALUES = load_yaml(ROOT / "examples" / "minimal" / "values.yaml")


def mutate(path: list[str], value: object) -> dict:
    """Return a deep copy of the minimal example with one value replaced."""
    values = copy.deepcopy(BASE_VALUES)
    node = values
    for key in path[:-1]:
        child = node.setdefault(key, {})
        if not isinstance(child, dict):
            raise TypeError(f"path {path}: {key} is not a mapping")
        node = child
    node[path[-1]] = value
    return values


# (description, values, substring expected in at least one validation error)
NEGATIVE_CASES: list[tuple[str, dict, str]] = [
    ("services is required", {}, "'services' is a required property"),
    (
        "unknown top-level key",
        mutate(["unexpected"], True),
        "Additional properties are not allowed",
    ),
    (
        "services must be a map",
        {"services": []},
        "is not of type 'object'",
    ),
    (
        "service entry must define image",
        {"services": {"api": {}}},
        "'image' is a required property",
    ),
    (
        "image must define repository",
        {"services": {"api": {"image": {}}}},
        "'repository' is a required property",
    ),
    (
        "unknown service field",
        mutate(["services", "api", "unexpected"], True),
        "Additional properties are not allowed",
    ),
    (
        "invalid workload type",
        mutate(["services", "api", "workload", "type"], "Job"),
        "'Job' is not one of ['Knative', 'Deployment']",
    ),
    (
        "invalid image pull policy",
        mutate(["services", "api", "image", "pullPolicy"], "Sometimes"),
        "'Sometimes' is not one of ['Always', 'IfNotPresent', 'Never']",
    ),
    (
        "negative minScale",
        mutate(["services", "api", "scaling", "minScale"], -1),
        "is less than the minimum of 0",
    ),
    (
        "unsupported postgres major version",
        mutate(["postgres", "version"], "13"),
        "'13' is not one of ['14', '15', '16', '17']",
    ),
    (
        "postgres instances below minimum",
        mutate(["postgres", "instances"], 0),
        "is less than the minimum of 1",
    ),
    (
        "postgres instances above maximum",
        mutate(["postgres", "instances"], 17),
        "is greater than the maximum of 16",
    ),
    (
        "dragonfly replicas above maximum",
        mutate(["dragonfly", "replicas"], 17),
        "is greater than the maximum of 16",
    ),
    (
        "dragonfly enabled must be boolean",
        mutate(["dragonfly", "enabled"], "yes"),
        "'yes' is not of type 'boolean'",
    ),
    (
        "object bucket entry must define storageClassName",
        mutate(["objectBuckets", "assets"], {}),
        "'storageClassName' is a required property",
    ),
    (
        "ping source key must be a DNS label",
        mutate(["pingsources", "Bad_Key"], {"sink": "api"}),
        "does not match",
    ),
    (
        "ping source sink must be non-empty",
        mutate(["pingsources", "nightly"], {"schedule": "0 * * * *", "sink": ""}),
        "should be non-empty",
    ),
    (
        "unknown broker field",
        mutate(["kafka", "broker", "unexpected"], True),
        "Additional properties are not allowed",
    ),
    (
        "broker bootstrap servers must not be empty",
        mutate(["kafka", "broker", "config", "bootstrapServers"], []),
        "should be non-empty",
    ),
    (
        "trigger must define subscriber",
        mutate(["kafka", "triggers", "order"], {}),
        "'subscriber' is a required property",
    ),
    (
        "unknown trigger field",
        mutate(["kafka", "triggers", "order"], {"subscriber": "api", "unexpected": True}),
        "Additional properties are not allowed",
    ),
    (
        "invalid trigger backoff policy",
        mutate(
            ["kafka", "triggers", "order"],
            {"subscriber": "api", "delivery": {"backoffPolicy": "random"}},
        ),
        "'random' is not one of ['linear', 'exponential']",
    ),
    (
        "trigger dlq maxScale below minimum",
        mutate(
            ["kafka", "triggers", "order"],
            {"subscriber": "api", "dlq": {"scaling": {"maxScale": 0}}},
        ),
        "is less than the minimum of 1",
    ),
    (
        "unknown kafka source net field",
        mutate(
            ["kafka", "sources", "events"],
            {"topic": "events", "net": {"unexpected": True}},
        ),
        "Additional properties are not allowed",
    ),
    (
        "invalid kafka source sasl mechanism",
        mutate(
            ["kafka", "sources", "events"],
            {"topic": "events", "net": {"sasl": {"mechanism": "SCRAM"}}},
        ),
        "'SCRAM' is not one of ['PLAIN', 'SCRAM-SHA-256', 'SCRAM-SHA-512']",
    ),
    (
        "kafka source net tls enabled must be boolean",
        mutate(
            ["kafka", "sources", "events"],
            {"topic": "events", "net": {"tls": {"enabled": "yes"}}},
        ),
        "'yes' is not of type 'boolean'",
    ),
    (
        "invalid kafka cluster provider",
        mutate(["kafka", "cluster", "provider"], "kinesis"),
        "'kinesis' is not one of ['strimzi', 'redpanda']",
    ),
    (
        "kafka cluster replicas below minimum",
        mutate(["kafka", "cluster", "replicas"], 0),
        "is less than the minimum of 1",
    ),
    (
        "kafka cluster replicas above maximum",
        mutate(["kafka", "cluster", "replicas"], 17),
        "is greater than the maximum of 16",
    ),
    (
        "kafka cluster name too long",
        mutate(["kafka", "cluster", "name"], "x" * 48),
        "is too long",
    ),
    (
        "kafka cluster name must be DNS-1123",
        mutate(["kafka", "cluster", "name"], "Bad_Name"),
        "does not match",
    ),
    (
        "invalid kafka cluster auth type",
        mutate(["kafka", "cluster", "auth", "type"], "mtls"),
        "'mtls' is not one of ['none', 'scram']",
    ),
    (
        "unknown kafka cluster field",
        mutate(["kafka", "cluster", "unexpected"], True),
        "Additional properties are not allowed",
    ),
    (
        "unknown redpanda cluster field",
        mutate(["kafka", "cluster", "redpanda", "unexpected"], True),
        "Additional properties are not allowed",
    ),
    (
        "kafka cluster tls certManager enabled must be boolean",
        mutate(["kafka", "cluster", "tls", "certManager", "enabled"], "yes"),
        "'yes' is not of type 'boolean'",
    ),
    (
        "kafka cluster tls certManager clientAuth must be boolean",
        mutate(["kafka", "cluster", "tls", "certManager", "clientAuth"], "yes"),
        "'yes' is not of type 'boolean'",
    ),
    (
        "invalid kafka cluster tls certManager issuerRef kind",
        mutate(
            ["kafka", "cluster", "tls", "certManager", "issuerRef", "kind"],
            "SelfSigned",
        ),
        "'SelfSigned' is not one of ['Issuer', 'ClusterIssuer', '']",
    ),
    (
        "kafka cluster tls certManager issuerRef name must be string",
        mutate(["kafka", "cluster", "tls", "certManager", "issuerRef", "name"], 123),
        "is not of type 'string'",
    ),
    (
        "kafka cluster tls certManager issuerRef group must be string",
        mutate(
            ["kafka", "cluster", "tls", "certManager", "issuerRef", "group"],
            ["cert-manager.io"],
        ),
        "is not of type 'string'",
    ),
    (
        "unknown kafka cluster tls certManager issuerRef field",
        mutate(["kafka", "cluster", "tls", "certManager", "issuerRef", "unexpected"], True),
        "Additional properties are not allowed",
    ),
    (
        "unknown kafka cluster tls certManager field",
        mutate(["kafka", "cluster", "tls", "certManager", "unexpected"], True),
        "Additional properties are not allowed",
    ),
    (
        "kafka cluster tls certManager caSecretName must be string",
        mutate(["kafka", "cluster", "tls", "certManager", "caSecretName"], 123),
        "is not of type 'string'",
    ),
    (
        "kafka cluster tls certManager caIssuerName must be string",
        mutate(["kafka", "cluster", "tls", "certManager", "caIssuerName"], 123),
        "is not of type 'string'",
    ),
    (
        "object bucket key longer than 53 characters",
        mutate(["objectBuckets", "a" * 54], {"storageClassName": "ceph-bucket"}),
        "is too long",
    ),
    (
        "flagger prometheusAddress was removed in the v1 API freeze",
        mutate(
            ["services", "api", "flagger", "metrics", "prometheusAddress"],
            "http://prometheus.observability.svc.cluster.local:9090",
        ),
        "Additional properties are not allowed",
    ),
    (
        "invalid flagger load tester scheme",
        mutate(["flagger", "loadTester", "scheme"], "ftp"),
        "'ftp' is not one of ['http', 'https']",
    ),
    (
        "invalid managed kafka listener port",
        mutate(["kafka", "cluster", "listeners", "plainPort"], 0),
        "is less than the minimum of 1",
    ),
    (
        "invalid pod monitor scheme",
        mutate(["postgres", "monitoring", "podMonitor", "scheme"], "ftp"),
        "'ftp' is not one of ['http', 'https']",
    ),
    (
        "invalid dlq port",
        mutate(["kafka", "sources", "events", "dlq", "port"], 0),
        "is less than the minimum of 1",
    ),
    (
        "unknown object bucket notification event",
        mutate(
            ["objectBuckets", "uploads"],
            {"storageClassName": "ceph-bucket", "notifications": {"read": {"enabled": True}}},
        ),
        "is not one of",
    ),
    (
        "unknown object bucket notification field",
        mutate(
            ["objectBuckets", "uploads"],
            {
                "storageClassName": "ceph-bucket",
                "notifications": {"put": {"enabled": True, "unexpected": True}},
            },
        ),
        "Additional properties are not allowed",
    ),
    (
        "invalid object bucket notification topic name",
        mutate(
            ["objectBuckets", "uploads"],
            {
                "storageClassName": "ceph-bucket",
                "notifications": {"put": {"enabled": True, "topicName": "Bad_Name"}},
            },
        ),
        "does not match",
    ),
    (
        "invalid object bucket notification filter name",
        mutate(
            ["objectBuckets", "uploads"],
            {
                "storageClassName": "ceph-bucket",
                "notifications": {
                    "put": {
                        "enabled": True,
                        "filter": {"keyFilters": [{"name": "contains", "value": "x"}]},
                    }
                },
            },
        ),
        "is not one of",
    ),
    (
        "invalid object bucket notification mechanism",
        mutate(
            ["objectBuckets", "uploads"],
            {
                "storageClassName": "ceph-bucket",
                "notifications": {"put": {"enabled": True, "mechanism": "SCRAM"}},
            },
        ),
        "is not one of",
    ),
    (
        "object bucket notification Secret ref requires a name",
        mutate(
            ["objectBuckets", "uploads"],
            {
                "storageClassName": "ceph-bucket",
                "notifications": {
                    "put": {"enabled": True, "userSecretRef": {"key": "user"}}
                },
            },
        ),
        "'name' is a required property",
    ),
    (
        "object bucket notification useSSL must be boolean",
        mutate(
            ["objectBuckets", "uploads"],
            {
                "storageClassName": "ceph-bucket",
                "notifications": {"put": {"enabled": True, "useSSL": "yes"}},
            },
        ),
        "'yes' is not of type 'boolean'",
    ),
    (
        "object bucket notification delivery retry must be integer",
        mutate(
            ["objectBuckets", "uploads"],
            {
                "storageClassName": "ceph-bucket",
                "notifications": {
                    "put": {"enabled": True, "delivery": {"retry": "3"}}
                },
            },
        ),
        "'3' is not of type 'integer'",
    ),
    (
        "object bucket notification delivery rejects misspelled field",
        mutate(
            ["objectBuckets", "uploads"],
            {
                "storageClassName": "ceph-bucket",
                "notifications": {
                    "put": {
                        "enabled": True,
                        "delivery": {"backoffPolcy": "linear"},
                    }
                },
            },
        ),
        "Additional properties are not allowed",
    ),
    (
        "object bucket notification delivery rejects unknown backoff policy",
        mutate(
            ["objectBuckets", "uploads"],
            {
                "storageClassName": "ceph-bucket",
                "notifications": {
                    "put": {
                        "enabled": True,
                        "delivery": {"backoffPolicy": "fixed"},
                    }
                },
            },
        ),
        "'fixed' is not one of ['linear', 'exponential']",
    ),
    (
        "object bucket notification dlq rejects misspelled field",
        mutate(
            ["objectBuckets", "uploads"],
            {
                "storageClassName": "ceph-bucket",
                "notifications": {
                    "put": {
                        "enabled": True,
                        "dlq": {"enabled": True, "scalling": {"maxScale": 2}},
                    }
                },
            },
        ),
        "Additional properties are not allowed",
    ),
    (
        "object bucket notification dlq port must be integer",
        mutate(
            ["objectBuckets", "uploads"],
            {
                "storageClassName": "ceph-bucket",
                "notifications": {
                    "put": {"enabled": True, "dlq": {"port": "8080"}}
                },
            },
        ),
        "'8080' is not of type 'integer'",
    ),
    (
        "object bucket notification dlq scaling maxScale below minimum",
        mutate(
            ["objectBuckets", "uploads"],
            {
                "storageClassName": "ceph-bucket",
                "notifications": {
                    "put": {
                        "enabled": True,
                        "dlq": {"scaling": {"maxScale": 0}},
                    }
                },
            },
        ),
        "is less than the minimum of 1",
    ),
    (
        "invalid object bucket binding mode",
        mutate(
            ["services", "api", "objectBuckets"],
            {"uploads": {"mode": "volume"}},
        ),
        "is not one of",
    ),
    (
        "unknown object bucket env name field",
        mutate(
            ["services", "api", "objectBuckets"],
            {"uploads": {"mode": "env", "envNames": {"bucket": "S3_BUCKET"}}},
        ),
        "Additional properties are not allowed",
    ),
]

# (description, values) pairs that must validate.
POSITIVE_CASES: list[tuple[str, dict]] = [
    (
        "chart default values",
        load_yaml(CHART_DEFAULTS),
    ),
    (
        "object bucket key of exactly 53 characters",
        mutate(["objectBuckets", "a" * 53], {"storageClassName": "ceph-bucket"}),
    ),
    (
        "kafka source without topic (defaults to events)",
        mutate(["kafka", "sources", "events"], {"sink": "api"}),
    ),
    (
        "object bucket application binding",
        mutate(
            ["services", "api", "objectBuckets"],
            {"uploads": {"mode": "env", "envNames": {"bucketName": "S3_BUCKET"}}},
        ),
    ),
    (
        "object bucket notification",
        mutate(
            ["objectBuckets", "uploads"],
            {
                "storageClassName": "ceph-bucket",
                "objectStore": {"name": "ceph-objectstore", "namespace": "rook-ceph"},
                "notifications": {
                    "put": {
                        "enabled": True,
                        "filter": {"keyFilters": [{"name": "prefix", "value": "uploads/"}]},
                    }
                },
            },
        ),
    ),
    (
        "object bucket notification Kafka auth and TLS",
        mutate(
            ["objectBuckets", "uploads"],
            {
                "storageClassName": "ceph-bucket",
                "objectStore": {"name": "ceph-objectstore", "namespace": "rook-ceph"},
                "notifications": {
                    "enabled": True,
                    "sink": "api",
                    "mechanism": "SCRAM-SHA-512",
                    "useSSL": True,
                    "disableVerifySSL": False,
                    "events": {
                        "put": {
                            "enabled": True,
                            "userSecretRef": {"name": "kafka-auth", "key": "user"},
                            "passwordSecretRef": {
                                "name": "kafka-auth",
                                "key": "password",
                            },
                        }
                    },
                },
            },
        ),
    ),
    (
        "object bucket notification delivery and DLQ settings",
        mutate(
            ["objectBuckets", "uploads"],
            {
                "storageClassName": "ceph-bucket",
                "notifications": {
                    "put": {
                        "enabled": True,
                        "delivery": {
                            "retry": 3,
                            "backoffPolicy": "linear",
                            "backoffDelay": "PT2S",
                        },
                        "dlq": {
                            "enabled": True,
                            "image": {
                                "repository": "example.com/dlq",
                                "tag": "v1",
                            },
                            "port": 8080,
                            "env": [{"name": "LOG_LEVEL", "value": "info"}],
                            "scaling": {"minScale": 0, "maxScale": 2},
                            "resources": {
                                "requests": {"cpu": "50m", "memory": "32Mi"},
                                "limits": {"cpu": "200m", "memory": "128Mi"},
                            },
                        },
                    }
                },
            },
        ),
    ),
    (
        "kafka cluster tls certManager full configuration",
        mutate(
            ["kafka", "cluster", "tls"],
            {
                "enabled": True,
                "certManager": {
                    "enabled": True,
                    "issuerRef": {
                        "name": "external-issuer",
                        "kind": "ClusterIssuer",
                        "group": "cert-manager.io",
                    },
                    "caSecretName": "custom-kafka-ca",
                    "caIssuerName": "custom-kafka-ca-issuer",
                    "clientAuth": True,
                },
            },
        ),
    ),
]


def main() -> int:
    with open(SCHEMA_PATH, encoding="utf-8") as handle:
        schema = json.load(handle)

    Draft202012Validator.check_schema(schema)
    validator = Draft202012Validator(schema)
    failures = 0

    example_paths = sorted(glob.glob(EXAMPLE_GLOB))
    if not example_paths:
        print("FAIL: no examples/*/values.yaml files found", file=sys.stderr)
        return 1

    for path in example_paths:
        errors = sorted(validator.iter_errors(load_yaml(path)), key=lambda e: list(e.path))
        if errors:
            failures += 1
            print(f"FAIL: {path} should validate but does not:", file=sys.stderr)
            for error in errors:
                print(f"  - {error.message}", file=sys.stderr)
        else:
            print(f"PASS: {Path(path).relative_to(ROOT)} validates")

    for description, values, expected in NEGATIVE_CASES:
        errors = sorted(validator.iter_errors(values), key=lambda e: list(e.path))
        if not errors:
            failures += 1
            print(f"FAIL: {description}: schema accepted invalid values", file=sys.stderr)
            continue
        if not any(expected in error.message for error in errors):
            failures += 1
            print(
                f"FAIL: {description}: expected an error containing {expected!r}",
                file=sys.stderr,
            )
            for error in errors:
                print(f"  - {error.message}", file=sys.stderr)
            continue
        print(f"PASS: {description} is rejected")

    for description, values in POSITIVE_CASES:
        errors = sorted(validator.iter_errors(values), key=lambda e: list(e.path))
        if errors:
            failures += 1
            print(f"FAIL: {description}: schema rejected valid values", file=sys.stderr)
            for error in errors:
                print(f"  - {error.message}", file=sys.stderr)
            continue
        print(f"PASS: {description} validates")

    if failures:
        print(f"test-values-schema: {failures} failure(s)", file=sys.stderr)
        return 1

    print(
        f"test-values-schema: OK "
        f"({len(example_paths)} examples, {len(NEGATIVE_CASES)} negative, "
        f"{len(POSITIVE_CASES)} positive cases)"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
