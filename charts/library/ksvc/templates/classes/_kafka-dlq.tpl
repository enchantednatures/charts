{{/*
ksvc.class.kafkaDlq — Render a DLQ Knative Service for a specific kafka source.
Expects context: dict with "root" (top-level context), "key" (source map key),
and "source" (the merged kafka source config dict containing dlq sub-config).
*/}}
{{- define "ksvc.class.kafkaDlq" -}}
{{- $dlq := .source.dlq -}}
{{- $syntheticNotification := and (kindIs "map" .source) (eq (index .source "_ksvcSyntheticNotificationSource" | default false) true) -}}
{{- $dlqNameHelper := ternary "ksvc.notificationKafkaDlqName" "ksvc.kafkaDlqName" $syntheticNotification -}}
{{- $dlqName := include $dlqNameHelper . -}}
apiVersion: serving.knative.dev/v1
kind: Service
metadata:
  name: {{ $dlqName }}
  namespace: {{ .root.Release.Namespace }}
  labels:
    {{- include "ksvc.labels" .root | nindent 4 }}
    app.kubernetes.io/component: dlq-handler
spec:
  template:
    metadata:
      annotations:
        autoscaling.knative.dev/min-scale: {{ $dlq.scaling.minScale | quote }}
        autoscaling.knative.dev/max-scale: {{ $dlq.scaling.maxScale | quote }}
    spec:
      containers:
        - name: dlq-handler
          image: {{ $dlq.image.repository }}:{{ $dlq.image.tag }}
          ports:
            - containerPort: {{ $dlq.port | default 8080 }}
          {{- with $dlq.env }}
          env:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          resources:
            {{- toYaml $dlq.resources | nindent 12 }}
{{- end }}
