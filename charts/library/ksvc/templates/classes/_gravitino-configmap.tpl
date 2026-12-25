{{/*
ksvc.class.gravitinoConfigMap — Server configuration for Apache Gravitino.
Contains non-secret properties only; JDBC usernames/passwords and S3
credentials are injected into the container from Secrets via secretKeyRef
(and merged by the image's rewrite_gravitino_server_config.py).
*/}}
{{- define "ksvc.class.gravitinoConfigMap" -}}
{{- $g := .Values.lakehouse.gravitino -}}
{{- $metastoreDriver := include "ksvc.gravitinoJdbcDriver" (dict "url" $g.metastore.jdbcUrl) -}}
{{- $icebergDriver := include "ksvc.gravitinoJdbcDriver" (dict "url" $g.iceberg.jdbc.url) -}}
{{- $warehouse := include "ksvc.gravitinoWarehouseUri" . -}}
{{- $endpoint := include "ksvc.gravitinoS3Endpoint" . -}}
{{- $region := include "ksvc.gravitinoS3Region" . -}}
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ include "ksvc.gravitinoConfigName" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "ksvc.gravitinoLabels" . | nindent 4 }}
  {{- $globalAnnotations := include "ksvc.annotations" . -}}
  {{- with $globalAnnotations }}
  annotations:
    {{- . | nindent 4 }}
  {{- end }}
data:
  gravitino.conf: |
    # Managed by the ksvc chart. Credentials are supplied from Kubernetes
    # Secrets via environment variables and merged at container startup.
    gravitino.server.shutdown.timeout = 3000
    gravitino.server.webserver.host = 0.0.0.0
    gravitino.server.webserver.httpPort = {{ $g.port }}
    gravitino.entity.store = relational
    gravitino.entity.store.relational = JDBCBackend
    gravitino.entity.store.relational.jdbcUrl = {{ $g.metastore.jdbcUrl }}
    gravitino.entity.store.relational.jdbcDriver = {{ $metastoreDriver }}
    gravitino.catalog.cache.evictionIntervalMs = 3600000
    gravitino.authorization.enable = false
    gravitino.auxService.names = iceberg-rest
    gravitino.iceberg-rest.classpath = /opt/gravitino/iceberg-rest-server/libs, /opt/gravitino/iceberg-rest-server/conf, /opt/gravitino/iceberg-bundles, /opt/gravitino/jdbc-drivers
    gravitino.iceberg-rest.host = 0.0.0.0
    gravitino.iceberg-rest.httpPort = {{ $g.iceberg.port }}
    gravitino.iceberg-rest.catalog-backend = jdbc
    gravitino.iceberg-rest.catalog-backend-name = {{ $g.iceberg.catalogName }}
    gravitino.iceberg-rest.uri = {{ $g.iceberg.jdbc.url }}
    gravitino.iceberg-rest.jdbc-driver = {{ $icebergDriver }}
    gravitino.iceberg-rest.jdbc-initialize = true
    gravitino.iceberg-rest.warehouse = {{ $warehouse }}
    gravitino.iceberg-rest.io-impl = org.apache.iceberg.aws.s3.S3FileIO
    {{- if $endpoint }}
    gravitino.iceberg-rest.s3-endpoint = {{ $endpoint }}
    {{- end }}
    {{- if $region }}
    gravitino.iceberg-rest.s3-region = {{ $region }}
    {{- end }}
    gravitino.iceberg-rest.s3-path-style-access = {{ $g.iceberg.warehouse.pathStyleAccess }}
{{- end }}

{{/*
ksvc.class.gravitinoConnectionMap — Non-secret connection metadata for
consumers (Iceberg REST URI, catalog name, warehouse URI). No credentials are
stored here; S3 credentials remain in the referenced claim Secret.
*/}}
{{- define "ksvc.class.gravitinoConnectionMap" -}}
{{- $g := .Values.lakehouse.gravitino -}}
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ include "ksvc.gravitinoConnectionName" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "ksvc.gravitinoLabels" . | nindent 4 }}
  {{- $globalAnnotations := include "ksvc.annotations" . -}}
  {{- with $globalAnnotations }}
  annotations:
    {{- . | nindent 4 }}
  {{- end }}
data:
  uri: {{ include "ksvc.gravitinoConnectionUri" . | quote }}
  catalog: {{ $g.iceberg.catalogName | quote }}
  warehouse: {{ include "ksvc.gravitinoWarehouseUri" . | quote }}
{{- end }}
