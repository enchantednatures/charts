{{/*
ksvc.class.cnpgDatabase — Render one CloudNativePG Database resource for a
postgres.databases entry. The resource name is deterministic from the release
and map key; spec.name defaults to the map key, spec.owner must reference a
role declared in postgres.roles.
Expects context: dict with "root" (top-level context), "key" (map key), and
"database" (entry config).
*/}}
{{- define "ksvc.class.cnpgDatabase" -}}
{{- $root := .root -}}
{{- $key := .key -}}
{{- $database := .database -}}
apiVersion: postgresql.cnpg.io/v1
kind: Database
metadata:
  name: {{ include "ksvc.postgresDatabaseName" (dict "root" $root "key" $key) }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "ksvc.labels" $root | nindent 4 }}
    app.kubernetes.io/component: database
  {{- $globalAnnotations := include "ksvc.annotations" $root -}}
  {{- with $globalAnnotations }}
  annotations:
    {{- . | nindent 4 }}
  {{- end }}
spec:
  cluster:
    name: {{ include "ksvc.postgresName" $root }}
  name: {{ $database.name | default $key | quote }}
  owner: {{ $database.owner | quote }}
  {{- if $database.encoding }}
  encoding: {{ $database.encoding | quote }}
  {{- end }}
  {{- if $database.template }}
  template: {{ $database.template | quote }}
  {{- end }}
  {{- if $database.ensure }}
  ensure: {{ $database.ensure }}
  {{- end }}
{{- end }}
