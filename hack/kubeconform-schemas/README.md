# Vendored kubeconform schemas

`kubeconform` resolves CRD schemas from the Datree CRDs catalog. This directory
vendors local overrides for schemas that are missing or stale in the catalog:

*   `sources.knative.dev/v1beta1` `KafkaSource` is not published by the catalog.
*   `cluster.redpanda.com/v1alpha2` `Redpanda` is published, but its catalog
    schema predates the `spec.clusterSpec.listeners.kafka.cert` and
    `requireClientAuth` fields used for TLS.

Local schemas are searched before the catalog schema locations, so these files
take precedence. Every other CRD is resolved from the catalog.

The JSON schema is derived from the upstream CRD in
[`knative-extensions/eventing-kafka-broker`](https://github.com/knative-extensions/eventing-kafka-broker)
at tag `knative-v1.17.0`, which matches `KAFKA_EVENTING_VERSION` in the
`Makefile`. The upstream CRD is Apache-2.0 licensed; that license applies to
the derived file in this directory.

Owner: repository maintainers. Tracking issue: #84.

## Regenerating

Replace the URL if `KAFKA_EVENTING_VERSION` advances, then run:

```bash
python3 - <<'PY'
import json
import pathlib
import urllib.request
import yaml

url = "https://raw.githubusercontent.com/knative-extensions/eventing-kafka-broker/knative-v1.17.0/control-plane/config/eventing-kafka-broker/100-source/100-kafka-source.yaml"
with urllib.request.urlopen(url) as response:
    crd = yaml.safe_load(response.read())

versions = {version["name"]: version for version in crd["spec"]["versions"]}
schema = versions["v1beta1"]["schema"]["openAPIV3Schema"]

def close_objects(node):
    if isinstance(node, dict):
        if node.get("type") == "object" and "properties" in node and "additionalProperties" not in node:
            node["additionalProperties"] = False
        for value in node.values():
            close_objects(value)
    elif isinstance(node, list):
        for value in node:
            close_objects(value)

close_objects(schema)
path = pathlib.Path("hack/kubeconform-schemas/sources.knative.dev/kafkasource_v1beta1.json")
path.write_text(json.dumps(schema, indent=2) + "\n", encoding="utf-8")
PY
```

Adding `additionalProperties: false` to every object that declares
`properties` mirrors the catalog's generated schemas, so `kubeconform -strict`
still rejects unknown fields.

The Redpanda schema is a copy of the catalog schema with the two Kafka listener
TLS properties added. Delete it and switch the workflow back to the catalog-only
order once the catalog schema includes those fields.

## Regenerating the Redpanda schema

```bash
mkdir -p hack/kubeconform-schemas/cluster.redpanda.com
curl -fsSL \
  https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/cluster.redpanda.com/redpanda_v1alpha2.json \
  -o hack/kubeconform-schemas/cluster.redpanda.com/redpanda_v1alpha2.json
python3 - <<'PY'
import json
from pathlib import Path

path = Path("hack/kubeconform-schemas/cluster.redpanda.com/redpanda_v1alpha2.json")
schema = json.loads(path.read_text())
kafka = schema["properties"]["spec"]["properties"]["clusterSpec"]["properties"]["listeners"]["properties"]["kafka"]
kafka["properties"]["cert"] = {
    "description": "References a specific TLS certificate for the Kafka listener.",
    "type": "string",
}
kafka["properties"]["requireClientAuth"] = {
    "description": "Require client certificates for the Kafka listener (mTLS).",
    "type": "boolean",
}
path.write_text(json.dumps(schema, indent=2) + "\n", encoding="utf-8")
PY
```
