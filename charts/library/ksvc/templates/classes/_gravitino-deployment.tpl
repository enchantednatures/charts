{{/*
ksvc.class.gravitinoDeployment — Render the Apache Gravitino server Deployment
(main server + embedded Iceberg REST auxiliary service).
*/}}
{{- define "ksvc.class.gravitinoDeployment" -}}
{{- $g := .Values.lakehouse.gravitino -}}
{{- $name := include "ksvc.gravitinoName" . -}}
{{- $claimName := include "ksvc.objectBucketName" (dict "root" . "key" $g.iceberg.warehouse.bucketRef) -}}
{{- $metastoreDriver := include "ksvc.gravitinoJdbcDriver" (dict "url" $g.metastore.jdbcUrl) -}}
{{- $icebergDriver := include "ksvc.gravitinoJdbcDriver" (dict "url" $g.iceberg.jdbc.url) -}}
{{- $warehouse := include "ksvc.gravitinoWarehouseUri" . -}}
{{- $endpoint := include "ksvc.gravitinoS3Endpoint" . -}}
{{- $region := include "ksvc.gravitinoS3Region" . -}}
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ $name }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "ksvc.gravitinoLabels" . | nindent 4 }}
  {{- $globalAnnotations := include "ksvc.annotations" . -}}
  {{- with $globalAnnotations }}
  annotations:
    {{- . | nindent 4 }}
  {{- end }}
spec:
  replicas: {{ $g.replicas }}
  selector:
    matchLabels:
      {{- include "ksvc.gravitinoSelectorLabels" . | nindent 6 }}
  template:
    metadata:
      labels:
        {{- include "ksvc.gravitinoLabels" . | nindent 8 }}
      annotations:
        checksum/gravitino-config: {{ include "ksvc.class.gravitinoConfigMap" . | sha256sum }}
    spec:
      {{- with $g.podSecurityContext }}
      securityContext:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      containers:
        - name: gravitino
          image: {{ printf "%s:%s" $g.image.repository $g.image.tag }}
          imagePullPolicy: {{ $g.image.pullPolicy }}
          command:
            - /bin/bash
            - -c
            - |
              set -e
              mkdir -p /tmp/gravitino/conf /tmp/gravitino/logs
              cp /etc/gravitino/gravitino.conf /tmp/gravitino/conf/gravitino.conf
              cp /opt/gravitino/conf/log4j2.properties /tmp/gravitino/conf/log4j2.properties
              cp /opt/gravitino/conf/gravitino-env.sh /tmp/gravitino/conf/gravitino-env.sh
              # The rewrite script uses relative conf/gravitino.conf paths.
              cd /tmp/gravitino
              python3 /opt/gravitino/docker/rewrite_gravitino_server_config.py
              export GRAVITINO_CONF_DIR=/tmp/gravitino/conf
              # Resolve relative classpath entries (e.g. Iceberg REST) from GRAVITINO_HOME.
              cd /opt/gravitino
              exec /opt/gravitino/bin/gravitino.sh run
          ports:
            - name: http
              containerPort: {{ $g.port }}
              protocol: TCP
            - name: iceberg
              containerPort: {{ $g.iceberg.port }}
              protocol: TCP
          env:
            - name: GRAVITINO_HOME
              value: /opt/gravitino
            - name: GRAVITINO_CONF_DIR
              value: /tmp/gravitino/conf
            - name: GRAVITINO_LOG_DIR
              value: /tmp/gravitino/logs
            - name: GRAVITINO_CLASSPATH
              value: "/opt/gravitino/jdbc-drivers/*:/opt/gravitino/iceberg-bundles/*"
            - name: GRAVITINO_SERVER_WEBSERVER_HOST
              value: "0.0.0.0"
            - name: GRAVITINO_SERVER_WEBSERVER_HTTP_PORT
              value: {{ $g.port | quote }}
            - name: GRAVITINO_ENTITY_STORE_RELATIONAL_JDBC_URL
              value: {{ $g.metastore.jdbcUrl | quote }}
            - name: GRAVITINO_ENTITY_STORE_RELATIONAL_JDBC_DRIVER
              value: {{ $metastoreDriver | quote }}
            - name: GRAVITINO_ENTITY_STORE_RELATIONAL_JDBC_USER
              valueFrom:
                secretKeyRef:
                  name: {{ $g.metastore.userSecretRef.name }}
                  key: {{ $g.metastore.userSecretRef.key }}
            - name: GRAVITINO_ENTITY_STORE_RELATIONAL_JDBC_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: {{ $g.metastore.passwordSecretRef.name }}
                  key: {{ $g.metastore.passwordSecretRef.key }}
            - name: GRAVITINO_AUX_SERVICE_NAMES
              value: iceberg-rest
            - name: GRAVITINO_ICEBERG_REST_CLASSPATH
              value: "/opt/gravitino/iceberg-rest-server/libs, /opt/gravitino/iceberg-rest-server/conf, /opt/gravitino/iceberg-bundles, /opt/gravitino/jdbc-drivers"
            - name: GRAVITINO_ICEBERG_REST_HOST
              value: "0.0.0.0"
            - name: GRAVITINO_ICEBERG_REST_HTTP_PORT
              value: {{ $g.iceberg.port | quote }}
            - name: GRAVITINO_ICEBERG_REST_CATALOG_BACKEND
              value: jdbc
            - name: GRAVITINO_ICEBERG_REST_URI
              value: {{ $g.iceberg.jdbc.url | quote }}
            - name: GRAVITINO_ICEBERG_REST_JDBC_DRIVER
              value: {{ $icebergDriver | quote }}
            - name: GRAVITINO_ICEBERG_REST_JDBC_USER
              valueFrom:
                secretKeyRef:
                  name: {{ $g.iceberg.jdbc.userSecretRef.name }}
                  key: {{ $g.iceberg.jdbc.userSecretRef.key }}
            - name: GRAVITINO_ICEBERG_REST_JDBC_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: {{ $g.iceberg.jdbc.passwordSecretRef.name }}
                  key: {{ $g.iceberg.jdbc.passwordSecretRef.key }}
            - name: GRAVITINO_ICEBERG_REST_WAREHOUSE
              value: {{ $warehouse | quote }}
            - name: GRAVITINO_ICEBERG_REST_IO_IMPL
              value: org.apache.iceberg.aws.s3.S3FileIO
            {{/* Gravitino 2.0.0 rewrite_gravitino_server_config.py maps
                 GRAVITINO_ICEBERG_REST_S3_ACCESS_KEY to
                 iceberg-rest.s3-access-key-id and SECRET_KEY to
                 iceberg-rest.s3-secret-access-key. */}}
            - name: GRAVITINO_ICEBERG_REST_S3_ACCESS_KEY
              valueFrom:
                secretKeyRef:
                  name: {{ $claimName }}
                  key: AWS_ACCESS_KEY_ID
            - name: GRAVITINO_ICEBERG_REST_S3_SECRET_KEY
              valueFrom:
                secretKeyRef:
                  name: {{ $claimName }}
                  key: AWS_SECRET_ACCESS_KEY
            {{- if $endpoint }}
            - name: GRAVITINO_ICEBERG_REST_S3_ENDPOINT
              value: {{ $endpoint | quote }}
            {{- end }}
            {{- if $region }}
            - name: GRAVITINO_ICEBERG_REST_S3_REGION
              value: {{ $region | quote }}
            {{- end }}
            - name: GRAVITINO_ICEBERG_REST_S3_PATH_STYLE_ACCESS
              value: {{ $g.iceberg.warehouse.pathStyleAccess | quote }}
          {{- with $g.resources }}
          resources:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          livenessProbe:
            httpGet:
              path: {{ $g.probes.liveness.path }}
              port: {{ $g.probes.liveness.port }}
            initialDelaySeconds: {{ $g.probes.liveness.initialDelaySeconds }}
            periodSeconds: {{ $g.probes.liveness.periodSeconds }}
            timeoutSeconds: {{ $g.probes.liveness.timeoutSeconds }}
            failureThreshold: {{ $g.probes.liveness.failureThreshold }}
          readinessProbe:
            httpGet:
              path: {{ $g.probes.readiness.path }}
              port: {{ $g.probes.readiness.port }}
            initialDelaySeconds: {{ $g.probes.readiness.initialDelaySeconds }}
            periodSeconds: {{ $g.probes.readiness.periodSeconds }}
            timeoutSeconds: {{ $g.probes.readiness.timeoutSeconds }}
            failureThreshold: {{ $g.probes.readiness.failureThreshold }}
          {{- with $g.securityContext }}
          securityContext:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          volumeMounts:
            - name: config
              mountPath: /etc/gravitino
              readOnly: true
            - name: tmp
              mountPath: /tmp
      volumes:
        - name: config
          configMap:
            name: {{ include "ksvc.gravitinoConfigName" . }}
        - name: tmp
          emptyDir: {}
{{- end }}
