{{/*
ksvc.kafkaBindingResolve — Resolve the effective connection settings for one
services.<key>.kafka binding. The result is returned as JSON so templates and
validators can inspect a single deterministic structure.

Context: dict with "root" (top-level chart context), "svcKey" (service map
key), and "binding" (the raw services.<key>.kafka map after defaults are
applied to kafka.* values).
*/}}
{{- define "ksvc.kafkaBindingResolve" -}}
{{- $root := .root -}}
{{- $svcKey := .svcKey -}}
{{- $binding := .binding -}}
{{- if not (kindIs "map" $binding) -}}{{- $binding = dict -}}{{- end -}}
{{- $kafka := $root.Values.kafka | default dict -}}
{{- $cluster := $kafka.cluster | default dict -}}
{{- $managed := eq (toString (index $cluster "enabled" | default false)) "true" -}}
{{- $clusterTLS := and $managed (eq (toString (dig "tls" "enabled" false $cluster)) "true") -}}
{{- $clusterSASL := and $managed (eq (toString (dig "auth" "type" "none" $cluster)) "scram") -}}

{{- $rawEnvNames := index $binding "envNames" | default dict -}}
{{- if not (kindIs "map" $rawEnvNames) -}}{{- $rawEnvNames = dict -}}{{- end -}}
{{- $envDefaults := dict
  "bootstrapServers" "KAFKA_BOOTSTRAP_SERVERS"
  "securityProtocol" "KAFKA_SECURITY_PROTOCOL"
  "saslMechanism" "KAFKA_SASL_MECHANISM"
  "saslUsername" "KAFKA_SASL_USERNAME"
  "saslPassword" "KAFKA_SASL_PASSWORD"
  "sslCaCert" "KAFKA_SSL_CA_CERT"
  "sslCert" "KAFKA_SSL_CERT"
  "sslKey" "KAFKA_SSL_KEY"
-}}
{{- $envNames := dict -}}
{{- range $field := list "bootstrapServers" "securityProtocol" "saslMechanism" "saslUsername" "saslPassword" "sslCaCert" "sslCert" "sslKey" -}}
  {{- $target := index $envDefaults $field -}}
  {{- if hasKey $rawEnvNames $field -}}
    {{- $raw := index $rawEnvNames $field -}}
    {{- if kindIs "invalid" $raw -}}{{- $target = "" -}}{{- else -}}{{- $target = toString $raw -}}{{- end -}}
  {{- end -}}
  {{- $_ := set $envNames $field $target -}}
{{- end -}}

{{- $rawTls := index $binding "tls" | default dict -}}
{{- if not (kindIs "map" $rawTls) -}}{{- $rawTls = dict -}}{{- end -}}
{{- $rawSasl := index $binding "sasl" | default dict -}}
{{- if not (kindIs "map" $rawSasl) -}}{{- $rawSasl = dict -}}{{- end -}}

{{- $tlsEnabledSet := and (hasKey $rawTls "enabled") (not (kindIs "invalid" (index $rawTls "enabled"))) -}}
{{- $tlsEnabledRaw := false -}}
{{- if $tlsEnabledSet -}}{{- $tlsEnabledRaw = eq (toString (index $rawTls "enabled")) "true" -}}{{- end -}}
{{- $saslEnabledSet := and (hasKey $rawSasl "enabled") (not (kindIs "invalid" (index $rawSasl "enabled"))) -}}
{{- $saslEnabledRaw := false -}}
{{- if $saslEnabledSet -}}{{- $saslEnabledRaw = eq (toString (index $rawSasl "enabled")) "true" -}}{{- end -}}

{{- $rawProtocol := "" -}}
{{- if and (hasKey $binding "securityProtocol") (kindIs "string" (index $binding "securityProtocol")) -}}
  {{- $rawProtocol = upper (trim (index $binding "securityProtocol")) -}}
{{- end -}}
{{- $protocolSet := ne $rawProtocol "" -}}
{{- $protocolTLS := or (eq $rawProtocol "SSL") (eq $rawProtocol "SASL_SSL") -}}
{{- $protocolSASL := or (eq $rawProtocol "SASL_PLAINTEXT") (eq $rawProtocol "SASL_SSL") -}}

{{- $tlsEnabled := false -}}
{{- $saslEnabled := false -}}
{{- if $managed -}}
  {{- $tlsEnabled = $clusterTLS -}}
  {{- $saslEnabled = $clusterSASL -}}
{{- else -}}
  {{- if $tlsEnabledSet -}}{{- $tlsEnabled = $tlsEnabledRaw -}}{{- else if $protocolSet -}}{{- $tlsEnabled = $protocolTLS -}}{{- end -}}
  {{- if $saslEnabledSet -}}{{- $saslEnabled = $saslEnabledRaw -}}{{- else if $protocolSet -}}{{- $saslEnabled = $protocolSASL -}}{{- end -}}
{{- end -}}
{{- $derivedProtocol := "PLAINTEXT" -}}
{{- if and $tlsEnabled $saslEnabled -}}{{- $derivedProtocol = "SASL_SSL" -}}
{{- else if $tlsEnabled -}}{{- $derivedProtocol = "SSL" -}}
{{- else if $saslEnabled -}}{{- $derivedProtocol = "SASL_PLAINTEXT" -}}{{- end -}}
{{- $securityProtocol := $derivedProtocol -}}
{{- if $protocolSet -}}{{- $securityProtocol = $rawProtocol -}}{{- end -}}

{{- $defaultBootstrap := $kafka.bootstrapServers | default (list "kafka.kafka.svc.cluster.local:9092") -}}
{{- if kindIs "string" $defaultBootstrap -}}{{- $defaultBootstrap = splitList "," $defaultBootstrap -}}{{- end -}}
{{- $normalizeServers := dict -}}
{{- $explicitServers := list -}}
{{- if and (hasKey $binding "bootstrapServers") (not (kindIs "invalid" (index $binding "bootstrapServers"))) -}}
  {{- $rawServers := index $binding "bootstrapServers" -}}
  {{- if kindIs "string" $rawServers -}}
    {{- range $part := splitList "," $rawServers -}}
      {{- $trimmed := trim $part -}}
      {{- if $trimmed -}}{{- $explicitServers = append $explicitServers $trimmed -}}{{- end -}}
    {{- end -}}
  {{- else if kindIs "slice" $rawServers -}}
    {{- range $part := $rawServers -}}
      {{- if not (kindIs "invalid" $part) -}}
        {{- $trimmed := trim (toString $part) -}}
        {{- if $trimmed -}}{{- $explicitServers = append $explicitServers $trimmed -}}{{- end -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- $bootstrapServers := list -}}
{{- if $managed -}}
  {{- $bootstrapServers = list (include "ksvc.kafkaBootstrapServers" $root) -}}
{{- else if gt (len $explicitServers) 0 -}}
  {{- $bootstrapServers = $explicitServers -}}
{{- else -}}
  {{- range $part := $defaultBootstrap -}}
    {{- $trimmed := trim (toString $part) -}}
    {{- if $trimmed -}}{{- $bootstrapServers = append $bootstrapServers $trimmed -}}{{- end -}}
  {{- end -}}
{{- end -}}
{{- if eq (len $bootstrapServers) 0 -}}
  {{- $bootstrapServers = list "kafka.kafka.svc.cluster.local:9092" -}}
{{- end -}}

{{- $caSecret := "" -}}
{{- $caKey := "ca.crt" -}}
{{- $certSecret := "" -}}
{{- $certKey := "tls.crt" -}}
{{- $keySecret := "" -}}
{{- $keyKey := "tls.key" -}}
{{- if $tlsEnabled -}}
  {{- if $managed -}}
    {{- $caSecret = include "ksvc.kafkaClientCASecretName" $root -}}
    {{- $cm := dig "tls" "certManager" (dict) $cluster -}}
    {{- if and (kindIs "map" $cm) (eq (toString (index $cm "enabled" | default false)) "true") (eq (toString (index $cm "clientAuth" | default false)) "true") -}}
      {{- $certSecret = include "ksvc.kafkaClientTLSSecretName" $root -}}
      {{- $keySecret = $certSecret -}}
    {{- end -}}
  {{- else -}}
    {{- if and (hasKey $rawTls "caCertSecret") (kindIs "string" (index $rawTls "caCertSecret")) -}}
      {{- $caSecret = trim (index $rawTls "caCertSecret") -}}
    {{- end -}}
    {{- if and (hasKey $rawTls "caCertKey") (kindIs "string" (index $rawTls "caCertKey")) -}}
      {{- $value := trim (index $rawTls "caCertKey") -}}
      {{- if $value -}}{{- $caKey = $value -}}{{- end -}}
    {{- end -}}
    {{- if and (hasKey $rawTls "certSecret") (kindIs "string" (index $rawTls "certSecret")) -}}
      {{- $certSecret = trim (index $rawTls "certSecret") -}}
    {{- end -}}
    {{- if and (hasKey $rawTls "certKey") (kindIs "string" (index $rawTls "certKey")) -}}
      {{- $value := trim (index $rawTls "certKey") -}}
      {{- if $value -}}{{- $certKey = $value -}}{{- end -}}
    {{- end -}}
    {{- if and (hasKey $rawTls "keySecret") (kindIs "string" (index $rawTls "keySecret")) -}}
      {{- $keySecret = trim (index $rawTls "keySecret") -}}
    {{- end -}}
    {{- if and (hasKey $rawTls "keyKey") (kindIs "string" (index $rawTls "keyKey")) -}}
      {{- $value := trim (index $rawTls "keyKey") -}}
      {{- if $value -}}{{- $keyKey = $value -}}{{- end -}}
    {{- end -}}
  {{- end -}}
{{- end -}}

{{- $saslMechanism := "SCRAM-SHA-512" -}}
{{- $saslUserSecret := "" -}}
{{- $saslUserKey := "user" -}}
{{- $saslPasswordSecret := "" -}}
{{- $saslPasswordKey := "password" -}}
{{- if and (hasKey $rawSasl "mechanism") (kindIs "string" (index $rawSasl "mechanism")) -}}
  {{- $value := trim (index $rawSasl "mechanism") -}}
  {{- if $value -}}{{- $saslMechanism = $value -}}{{- end -}}
{{- end -}}
{{- if $saslEnabled -}}
  {{- if $managed -}}
    {{- $saslMechanism = "SCRAM-SHA-512" -}}
    {{- $saslUserSecret = include "ksvc.kafkaBindingAuthSecretName" $root -}}
    {{- $saslPasswordSecret = include "ksvc.kafkaUserSecretName" $root -}}
  {{- else -}}
    {{- if and (hasKey $rawSasl "userSecret") (kindIs "string" (index $rawSasl "userSecret")) -}}
      {{- $saslUserSecret = trim (index $rawSasl "userSecret") -}}
    {{- end -}}
    {{- if and (hasKey $rawSasl "userKey") (kindIs "string" (index $rawSasl "userKey")) -}}
      {{- $value := trim (index $rawSasl "userKey") -}}
      {{- if $value -}}{{- $saslUserKey = $value -}}{{- end -}}
    {{- end -}}
    {{- if and (hasKey $rawSasl "passwordSecret") (kindIs "string" (index $rawSasl "passwordSecret")) -}}
      {{- $saslPasswordSecret = trim (index $rawSasl "passwordSecret") -}}
    {{- end -}}
    {{- if and (hasKey $rawSasl "passwordKey") (kindIs "string" (index $rawSasl "passwordKey")) -}}
      {{- $value := trim (index $rawSasl "passwordKey") -}}
      {{- if $value -}}{{- $saslPasswordKey = $value -}}{{- end -}}
    {{- end -}}
  {{- end -}}
{{- end -}}

{{- $caPath := "/etc/ssl/kafka/ca/ca.crt" -}}
{{- $certPath := "/etc/ssl/kafka/client-cert/tls.crt" -}}
{{- $keyPath := "/etc/ssl/kafka/client-key/tls.key" -}}

{{- $configMapData := dict "KAFKA_BOOTSTRAP_SERVERS" (join "," $bootstrapServers) "KAFKA_SECURITY_PROTOCOL" $securityProtocol -}}
{{- if $saslEnabled -}}
  {{- $_ := set $configMapData "KAFKA_SASL_MECHANISM" $saslMechanism -}}
{{- end -}}
{{- if $tlsEnabled -}}
  {{- $_ := set $configMapData "KAFKA_SSL_CA_CERT" $caPath -}}
  {{- if and $certSecret $keySecret -}}
    {{- $_ := set $configMapData "KAFKA_SSL_CERT" $certPath -}}
    {{- $_ := set $configMapData "KAFKA_SSL_KEY" $keyPath -}}
  {{- end -}}
{{- end -}}
{{- $signature := toJson $configMapData -}}

{{- $topicsEnv := list -}}
{{- $rawTopics := index $rawEnvNames "topics" | default dict -}}
{{- if kindIs "map" $rawTopics -}}
  {{- $publishTopics := $kafka.topics | default dict -}}
  {{- range $topicKey := keys $rawTopics | sortAlpha -}}
    {{- $target := index $rawTopics $topicKey | default "" | toString -}}
    {{- if and $target (hasKey $publishTopics $topicKey) -}}
      {{- $entry := index $publishTopics $topicKey -}}
      {{- $topicName := $topicKey -}}
      {{- if and (kindIs "map" $entry) (hasKey $entry "topic") (kindIs "string" (index $entry "topic")) (ne (index $entry "topic") "") -}}
        {{- $topicName = index $entry "topic" -}}
      {{- end -}}
      {{- $topicsEnv = append $topicsEnv (dict "key" $topicKey "name" $target "value" $topicName) -}}
    {{- end -}}
  {{- end -}}
{{- end -}}

{{- $sourcesEnv := list -}}
{{- $rawSources := index $rawEnvNames "sources" | default dict -}}
{{- if kindIs "map" $rawSources -}}
  {{- $sources := $kafka.sources | default dict -}}
  {{- range $sourceKey := keys $rawSources | sortAlpha -}}
    {{- $target := index $rawSources $sourceKey | default "" | toString -}}
    {{- if and $target (hasKey $sources $sourceKey) -}}
      {{- $entry := index $sources $sourceKey -}}
      {{- $topicName := "events" -}}
      {{- if and (kindIs "map" $entry) (hasKey $entry "topic") (kindIs "string" (index $entry "topic")) (ne (index $entry "topic") "") -}}
        {{- $topicName = index $entry "topic" -}}
      {{- end -}}
      {{- $sourcesEnv = append $sourcesEnv (dict "key" $sourceKey "name" $target "value" $topicName) -}}
    {{- end -}}
  {{- end -}}
{{- end -}}

{{- $configMapName := "" -}}
{{- if and (hasKey $binding "configMapName") (kindIs "string" (index $binding "configMapName")) -}}
  {{- $configMapName = trim (index $binding "configMapName") -}}
{{- end -}}
{{- $mode := "env" -}}
{{- if and (hasKey $binding "mode") (kindIs "string" (index $binding "mode")) -}}
  {{- $value := trim (index $binding "mode") -}}
  {{- if $value -}}{{- $mode = $value -}}{{- end -}}
{{- end -}}

{{- $resolved := dict
  "svcKey" $svcKey
  "mode" $mode
  "configMapName" $configMapName
  "envNames" $envNames
  "topicsEnv" $topicsEnv
  "sourcesEnv" $sourcesEnv
  "bootstrapServers" $bootstrapServers
  "bootstrapServersText" (join "," $bootstrapServers)
  "securityProtocol" $securityProtocol
  "tlsEnabled" $tlsEnabled
  "tlsCaCertSecret" $caSecret
  "tlsCaCertKey" $caKey
  "tlsCertSecret" $certSecret
  "tlsCertKey" $certKey
  "tlsKeySecret" $keySecret
  "tlsKeyKey" $keyKey
  "saslEnabled" $saslEnabled
  "saslMechanism" $saslMechanism
  "saslUserSecret" $saslUserSecret
  "saslUserKey" $saslUserKey
  "saslPasswordSecret" $saslPasswordSecret
  "saslPasswordKey" $saslPasswordKey
  "managed" $managed
  "configMapData" $configMapData
  "signature" $signature
-}}
{{- toJson $resolved -}}
{{- end -}}

{{/*
ksvc.kafkaConnectionName — Base name of the chart-managed Kafka connection
ConfigMap. Keeps the `-kafka-connection` suffix within 63 characters.
*/}}
{{- define "ksvc.kafkaConnectionName" -}}
{{- $base := include "ksvc.fullname" . | replace "_" "-" | trunc 46 | trimSuffix "-" -}}
{{- printf "%s-kafka-connection" $base -}}
{{- end }}

{{/*
ksvc.kafkaConnectionPerServiceName — Per-service fallback ConfigMap name when
two bound services resolve to different Kafka connection metadata.
*/}}
{{- define "ksvc.kafkaConnectionPerServiceName" -}}
{{- $base := printf "%s-%s-kafka-connection" (include "ksvc.fullname" .root) .svcKey | replace "_" "-" -}}
{{- if gt (len $base) 63 -}}
{{- include "ksvc.hashTruncateName" (dict "name" $base "maxLength" 63) -}}
{{- else -}}
{{- $base | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end }}

{{/*
ksvc.kafkaBindingMapName — Effective ConfigMap name used by one service's Kafka
binding. Bindings with an explicit configMapName keep it; otherwise the first
unique connection shape gets <fullname>-kafka-connection and additional shapes
get deterministic per-service names.
*/}}
{{- define "ksvc.kafkaBindingMapName" -}}
{{- $root := .root -}}
{{- $targetKey := .svcKey -}}
{{- $services := $root.Values.services | default dict -}}
{{- $base := include "ksvc.kafkaConnectionName" $root -}}
{{- $seen := dict -}}
{{- $first := true -}}
{{- $targetName := "" -}}
{{- if kindIs "map" $services -}}
  {{- range $svcKey := keys $services | sortAlpha -}}
    {{- $svc := index $services $svcKey -}}
    {{- if and (kindIs "map" $svc) (hasKey $svc "kafka") -}}
      {{- $binding := index $svc "kafka" -}}
      {{- if kindIs "map" $binding -}}
        {{- $explicit := "" -}}
        {{- if and (hasKey $binding "configMapName") (kindIs "string" (index $binding "configMapName")) -}}
          {{- $explicit = trim (index $binding "configMapName") -}}
        {{- end -}}
        {{- $name := $explicit -}}
        {{- if not $name -}}
          {{- $resolved := include "ksvc.kafkaBindingResolve" (dict "root" $root "svcKey" $svcKey "binding" $binding) | fromJson -}}
          {{- $sig := $resolved.signature -}}
          {{- if not (hasKey $seen $sig) -}}
            {{- $assigned := "" -}}
            {{- if $first -}}
              {{- $assigned = $base -}}
              {{- $first = false -}}
            {{- else -}}
              {{- $assigned = include "ksvc.kafkaConnectionPerServiceName" (dict "root" $root "svcKey" $svcKey) -}}
            {{- end -}}
            {{- $_ := set $seen $sig $assigned -}}
          {{- end -}}
          {{- $name = index $seen $sig -}}
        {{- end -}}
        {{- if eq $svcKey $targetKey -}}{{- $targetName = $name -}}{{- end -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- $targetName -}}
{{- end }}

{{/*
ksvc.kafkaBindingConnectionMaps — Return JSON list of chart-managed connection
ConfigMaps to render (only bindings without an explicit configMapName).
*/}}
{{- define "ksvc.kafkaBindingConnectionMaps" -}}
{{- $root := . -}}
{{- $services := $root.Values.services | default dict -}}
{{- $base := include "ksvc.kafkaConnectionName" $root -}}
{{- $seen := dict -}}
{{- $first := true -}}
{{- $maps := list -}}
{{- if kindIs "map" $services -}}
  {{- range $svcKey := keys $services | sortAlpha -}}
    {{- $svc := index $services $svcKey -}}
    {{- if and (kindIs "map" $svc) (hasKey $svc "kafka") -}}
      {{- $binding := index $svc "kafka" -}}
      {{- if kindIs "map" $binding -}}
        {{- $explicit := "" -}}
        {{- if and (hasKey $binding "configMapName") (kindIs "string" (index $binding "configMapName")) -}}
          {{- $explicit = trim (index $binding "configMapName") -}}
        {{- end -}}
        {{- if not $explicit -}}
          {{- $resolved := include "ksvc.kafkaBindingResolve" (dict "root" $root "svcKey" $svcKey "binding" $binding) | fromJson -}}
          {{- $sig := $resolved.signature -}}
          {{- if not (hasKey $seen $sig) -}}
            {{- $name := "" -}}
            {{- if $first -}}
              {{- $name = $base -}}
              {{- $first = false -}}
            {{- else -}}
              {{- $name = include "ksvc.kafkaConnectionPerServiceName" (dict "root" $root "svcKey" $svcKey) -}}
            {{- end -}}
            {{- $_ := set $seen $sig $name -}}
            {{- $maps = append $maps (dict "name" $name "data" $resolved.configMapData) -}}
          {{- end -}}
        {{- end -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- toJson $maps -}}
{{- end }}

{{/*
ksvc.hasKafkaBinding — "true" when at least one service opts into the Kafka
connection binding.
*/}}
{{- define "ksvc.hasKafkaBinding" -}}
{{- $found := false -}}
{{- $services := .Values.services | default dict -}}
{{- if kindIs "map" $services -}}
  {{- range $svcKey, $svc := $services -}}
    {{- if and (kindIs "map" $svc) (hasKey $svc "kafka") -}}
      {{- if kindIs "map" (index $svc "kafka") -}}{{- $found = true -}}{{- end -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- if $found -}}true{{- end -}}
{{- end }}

{{/*
ksvc.hasManagedKafkaBindingSasl — "true" when a bound service uses the managed
cluster's SCRAM credentials, so the username Secret must be rendered.
*/}}
{{- define "ksvc.hasManagedKafkaBindingSasl" -}}
{{- $found := false -}}
{{- $services := .Values.services | default dict -}}
{{- if kindIs "map" $services -}}
  {{- range $svcKey := keys $services | sortAlpha -}}
    {{- $svc := index $services $svcKey -}}
    {{- if and (kindIs "map" $svc) (hasKey $svc "kafka") -}}
      {{- $binding := index $svc "kafka" -}}
      {{- if kindIs "map" $binding -}}
        {{- $resolved := include "ksvc.kafkaBindingResolve" (dict "root" $ "svcKey" $svcKey "binding" $binding) | fromJson -}}
        {{- if and $resolved.managed $resolved.saslEnabled -}}{{- $found = true -}}{{- end -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- if $found -}}true{{- end -}}
{{- end }}

{{/*
ksvc.kafkaBindingAuthSecretName — Chart-rendered Secret holding the managed
Kafka username for service bindings. The password stays in the managed
KafkaUser/User Secret.
*/}}
{{- define "ksvc.kafkaBindingAuthSecretName" -}}
{{- $base := include "ksvc.fullname" . | replace "_" "-" | trunc 44 | trimSuffix "-" -}}
{{- printf "%s-kafka-binding-auth" $base -}}
{{- end }}

{{/*
ksvc.class.kafkaConnectionMap — Render one non-secret Kafka connection ConfigMap.
Context: dict with "root", "name", and "data".
*/}}
{{- define "ksvc.class.kafkaConnectionMap" -}}
{{- $root := .root -}}
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ .name }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "ksvc.labels" $root | nindent 4 }}
    app.kubernetes.io/component: kafka-connection
  {{- $globalAnnotations := include "ksvc.annotations" $root -}}
  {{- with $globalAnnotations }}
  annotations:
    {{- . | nindent 4 }}
  {{- end }}
data:
{{- range $key := keys .data | sortAlpha }}
  {{ $key }}: {{ index $.data $key | toString | quote }}
{{- end }}
{{- end }}

{{/*
ksvc.class.kafkaBindingAuthSecret — Render the managed Kafka username Secret
used by SCRAM service bindings.
*/}}
{{- define "ksvc.class.kafkaBindingAuthSecret" -}}
apiVersion: v1
kind: Secret
metadata:
  name: {{ include "ksvc.kafkaBindingAuthSecretName" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "ksvc.labels" . | nindent 4 }}
    app.kubernetes.io/component: kafka-binding-auth
  {{- $globalAnnotations := include "ksvc.annotations" . -}}
  {{- if $globalAnnotations }}
  annotations:
    {{- $globalAnnotations | nindent 4 }}
  {{- end }}
type: Opaque
stringData:
  user: {{ include "ksvc.kafkaUserName" . | quote }}
{{- end }}
