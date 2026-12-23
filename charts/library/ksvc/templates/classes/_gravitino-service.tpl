{{/*
ksvc.class.gravitinoService — Expose the Gravitino main server and the
embedded Iceberg REST catalog service.
*/}}
{{- define "ksvc.class.gravitinoService" -}}
{{- $g := .Values.lakehouse.gravitino -}}
apiVersion: v1
kind: Service
metadata:
  name: {{ include "ksvc.gravitinoName" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "ksvc.gravitinoLabels" . | nindent 4 }}
    {{- with $g.service.labels }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
  {{- $globalAnnotations := include "ksvc.annotations" . -}}
  {{- if or $globalAnnotations $g.service.annotations }}
  annotations:
    {{- with $globalAnnotations }}
    {{- . | nindent 4 }}
    {{- end }}
    {{- with $g.service.annotations }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
  {{- end }}
spec:
  type: {{ $g.service.type }}
  selector:
    {{- include "ksvc.gravitinoSelectorLabels" . | nindent 4 }}
  ports:
    - name: http
      port: {{ $g.service.port }}
      targetPort: {{ $g.port }}
      protocol: TCP
    - name: iceberg
      port: {{ $g.iceberg.port }}
      targetPort: {{ $g.iceberg.port }}
      protocol: TCP
{{- end }}
