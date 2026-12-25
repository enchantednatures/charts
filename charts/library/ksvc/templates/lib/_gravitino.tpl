{{/*
Gravitino/Iceberg derivation helpers.

The server is rendered only when `lakehouse.gravitino.enabled` is true; these
helpers assume defaults have been applied and validators have accepted the
configuration.
*/}}

{{- define "ksvc.gravitinoWarehouseBucket" -}}
{{- $g := .Values.lakehouse.gravitino -}}
{{- $ref := $g.iceberg.warehouse.bucketRef | default "" | toString -}}
{{- $buckets := .Values.objectBuckets | default dict -}}
{{- if and $ref (hasKey $buckets $ref) -}}
{{- $entry := index $buckets $ref -}}
{{- $entry.bucketName | default "" | toString -}}
{{- end -}}
{{- end }}

{{- define "ksvc.gravitinoWarehouseUri" -}}
{{- $g := .Values.lakehouse.gravitino -}}
{{- $bucketName := include "ksvc.gravitinoWarehouseBucket" . -}}
{{- if $bucketName -}}
{{- $base := printf "s3://%s/" $bucketName -}}
{{- $path := ($g.iceberg.warehouse.path | default "" | toString) | trimPrefix "/" -}}
{{- if $path -}}
{{- printf "%s%s" $base $path -}}
{{- else -}}
{{- $base -}}
{{- end -}}
{{- end -}}
{{- end }}

{{- define "ksvc.gravitinoS3Endpoint" -}}
{{- $g := .Values.lakehouse.gravitino -}}
{{- $override := $g.iceberg.warehouse.endpointURL | default "" | toString -}}
{{- if $override -}}
{{- $override -}}
{{- else -}}
{{- $ref := $g.iceberg.warehouse.bucketRef | default "" | toString -}}
{{- $buckets := .Values.objectBuckets | default dict -}}
{{- if and $ref (hasKey $buckets $ref) -}}
{{- (index $buckets $ref).endpointURL | default "" | toString -}}
{{- end -}}
{{- end -}}
{{- end }}

{{- define "ksvc.gravitinoS3Region" -}}
{{- $g := .Values.lakehouse.gravitino -}}
{{- $override := $g.iceberg.warehouse.region | default "" | toString -}}
{{- if $override -}}
{{- $override -}}
{{- else -}}
{{- $ref := $g.iceberg.warehouse.bucketRef | default "" | toString -}}
{{- $buckets := .Values.objectBuckets | default dict -}}
{{- if and $ref (hasKey $buckets $ref) -}}
{{- (index $buckets $ref).region | default "" | toString -}}
{{- end -}}
{{- end -}}
{{- end }}

{{- define "ksvc.gravitinoJdbcDriver" -}}
{{- $url := .url | default "" | toString -}}
{{- if hasPrefix "jdbc:postgresql:" $url -}}
{{- printf "org.postgresql.Driver" -}}
{{- else if hasPrefix "jdbc:mysql:" $url -}}
{{- printf "com.mysql.cj.jdbc.Driver" -}}
{{- else -}}
{{- printf "" -}}
{{- end -}}
{{- end }}

{{- define "ksvc.gravitinoConnectionUri" -}}
{{- $g := .Values.lakehouse.gravitino -}}
{{- $name := include "ksvc.gravitinoName" . -}}
{{- $ns := .Release.Namespace | default "default" -}}
{{- $domain := include "ksvc.clusterDomain" . -}}
{{- printf "http://%s.%s.svc.%s:%d/iceberg" $name $ns $domain (int $g.iceberg.port) -}}
{{- end }}

{{- define "ksvc.gravitinoLabels" -}}
{{ include "ksvc.labels" . }}
app.kubernetes.io/component: lakehouse
{{- end }}

{{- define "ksvc.gravitinoSelectorLabels" -}}
{{ include "ksvc.selectorLabels" . }}
{{- end }}
