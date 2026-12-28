{{/*
Validate required values at template render time.
Call this from the loader to catch misconfigurations early.
*/}}
{{- define "ksvc.validate" -}}
  {{/* services map must exist, be a map, and have at least one entry.
       Use kindOf so a nil value is rejected before len is evaluated. */}}
  {{- $services := .Values.services -}}
  {{- $servicesKind := kindOf $services -}}
  {{- if eq $servicesKind "invalid" -}}
    {{- fail "services is required and must contain at least one service entry" -}}
  {{- else if ne $servicesKind "map" -}}
    {{- fail "services must be a map (e.g. services: { api: { ... } })" -}}
  {{- else if eq (len $services) 0 -}}
    {{- fail "services must contain at least one service entry" -}}
  {{- end -}}

  {{/* each service must have image.repository */}}
  {{- range $key, $svc := .Values.services -}}
    {{- if not $svc.image -}}
      {{- fail (printf "services.%s.image is required" $key) -}}
    {{- end -}}
    {{- if not $svc.image.repository -}}
      {{- fail (printf "services.%s.image.repository is required" $key) -}}
    {{- end -}}
    {{- if not (kindIs "string" $svc.serviceAccountName) -}}
      {{- fail (printf "services.%s.serviceAccountName must be a string (got %v)" $key $svc.serviceAccountName) -}}
    {{- end -}}
    {{- if $svc.serviceAccountName -}}
      {{- $serviceAccountName := toString $svc.serviceAccountName -}}
      {{- if gt (len $serviceAccountName) 253 -}}
        {{- fail (printf "services.%s.serviceAccountName must be at most 253 characters (got %d)" $key (len $serviceAccountName)) -}}
      {{- end -}}
      {{- if not (regexMatch "^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$" $serviceAccountName) -}}
        {{- fail (printf "services.%s.serviceAccountName must be a valid Kubernetes ServiceAccount name: a DNS-1123 subdomain of lowercase letters, digits, '-' or '.', with each dot-separated component starting and ending with a letter or digit (max 253 chars total, no empty components) (got %q)" $key $serviceAccountName) -}}
      {{- end -}}
    {{- end -}}
    {{/* scaling must be a map; a nil/non-map cannot render and must fail cleanly */}}
    {{- if not (kindIs "map" $svc.scaling) -}}
      {{- fail (printf "services.%s.scaling must be a map (got %v)" $key $svc.scaling) -}}
    {{- end -}}
    {{- include "ksvc.validate.requireInteger" (dict "value" $svc.scaling.minScale "path" (printf "services.%s.scaling.minScale" $key)) -}}
    {{- $minScale := int $svc.scaling.minScale -}}
    {{- include "ksvc.validate.requireInteger" (dict "value" $svc.scaling.maxScale "path" (printf "services.%s.scaling.maxScale" $key)) -}}
    {{- $maxScale := int $svc.scaling.maxScale -}}
    {{- include "ksvc.validate.requireInteger" (dict "value" $svc.scaling.target "path" (printf "services.%s.scaling.target" $key)) -}}
    {{- $target := int $svc.scaling.target -}}
    {{- include "ksvc.validate.requireInteger" (dict "value" $svc.scaling.containerConcurrency "path" (printf "services.%s.scaling.containerConcurrency" $key)) -}}
    {{- $containerConcurrency := int $svc.scaling.containerConcurrency -}}
    {{- include "ksvc.validate.requireInteger" (dict "value" $svc.scaling.timeoutSeconds "path" (printf "services.%s.scaling.timeoutSeconds" $key)) -}}
    {{- $timeoutSeconds := int $svc.scaling.timeoutSeconds -}}
    {{- if lt $minScale 0 -}}
      {{- fail (printf "services.%s.scaling.minScale must be >= 0 (got %d)" $key $minScale) -}}
    {{- end -}}
    {{- if lt $maxScale 1 -}}
      {{- fail (printf "services.%s.scaling.maxScale must be >= 1 (got %d)" $key $maxScale) -}}
    {{- end -}}
    {{- if gt $minScale $maxScale -}}
      {{- fail (printf "services.%s.scaling: minScale (%d) must be <= maxScale (%d)" $key $minScale $maxScale) -}}
    {{- end -}}
    {{- if lt $target 1 -}}
      {{- fail (printf "services.%s.scaling.target must be >= 1 (got %d)" $key $target) -}}
    {{- end -}}
    {{- if lt $containerConcurrency 0 -}}
      {{- fail (printf "services.%s.scaling.containerConcurrency must be >= 0 (got %d)" $key $containerConcurrency) -}}
    {{- end -}}
    {{- if lt $timeoutSeconds 1 -}}
      {{- fail (printf "services.%s.scaling.timeoutSeconds must be >= 1 (got %d)" $key $timeoutSeconds) -}}
    {{- end -}}
    {{/* workload validation (Knative default, or standard Deployment work-alike) */}}
    {{/* workload must be a map; a nil/non-map cannot render and must fail cleanly */}}
    {{- if not (kindIs "map" $svc.workload) -}}
      {{- fail (printf "services.%s.workload must be a map (got %v)" $key $svc.workload) -}}
    {{- end -}}
    {{- if not (has $svc.workload.type (list "Knative" "Deployment")) -}}
      {{- fail (printf "services.%s.workload.type must be one of Knative|Deployment (got %v)" $key $svc.workload.type) -}}
    {{- end -}}
    {{/* strategy must be a map with a string type; consumer wrappers bypass values.schema.json */}}
    {{- if not (kindIs "map" $svc.workload.strategy) -}}
      {{- fail (printf "services.%s.workload.strategy must be a map (got %v)" $key $svc.workload.strategy) -}}
    {{- end -}}
    {{- if not (kindIs "string" $svc.workload.strategy.type) -}}
      {{- fail (printf "services.%s.workload.strategy.type must be a string (got %v)" $key $svc.workload.strategy.type) -}}
    {{- end -}}
    {{- if not (has $svc.workload.strategy.type (list "RollingUpdate" "Recreate")) -}}
      {{- fail (printf "services.%s.workload.strategy.type must be one of RollingUpdate|Recreate (got %v)" $key $svc.workload.strategy.type) -}}
    {{- end -}}
    {{- if and (eq $svc.workload.strategy.type "Recreate") (ne $svc.workload.type "Deployment") -}}
      {{- fail (printf "services.%s.workload.strategy.type: Recreate requires workload.type: Deployment (got %v)" $key $svc.workload.type) -}}
    {{- end -}}
    {{- if and (eq $svc.workload.strategy.type "Recreate") (or (ne (toString $svc.workload.strategy.maxUnavailable) "0") (ne (toString $svc.workload.strategy.maxSurge) "1")) -}}
      {{- fail (printf "services.%s.workload.strategy: type Recreate cannot be combined with non-default maxUnavailable/maxSurge — those fields apply only to RollingUpdate; remove them (defaults are maxUnavailable: 0, maxSurge: 1) or set type: RollingUpdate" $key) -}}
    {{- end -}}
    {{- include "ksvc.validate.requireInteger" (dict "value" $svc.workload.replicas "path" (printf "services.%s.workload.replicas" $key)) -}}
    {{- $replicas := int $svc.workload.replicas -}}
    {{- if lt $replicas 1 -}}
      {{- fail (printf "services.%s.workload.replicas must be >= 1 (got %d)" $key $replicas) -}}
    {{- end -}}
    {{- include "ksvc.validate.requireInteger" (dict "value" $svc.workload.terminationGracePeriodSeconds "path" (printf "services.%s.workload.terminationGracePeriodSeconds" $key)) -}}
    {{- $terminationGracePeriodSeconds := int $svc.workload.terminationGracePeriodSeconds -}}
    {{- if lt $terminationGracePeriodSeconds 0 -}}
      {{- fail (printf "services.%s.workload.terminationGracePeriodSeconds must be >= 0 (got %d)" $key $terminationGracePeriodSeconds) -}}
    {{- end -}}
    {{- include "ksvc.validate.requireInteger" (dict "value" $svc.workload.preStopSleepSeconds "path" (printf "services.%s.workload.preStopSleepSeconds" $key)) -}}
    {{- $preStopSleepSeconds := int $svc.workload.preStopSleepSeconds -}}
    {{- if lt $preStopSleepSeconds 0 -}}
      {{- fail (printf "services.%s.workload.preStopSleepSeconds must be >= 0 (got %d)" $key $preStopSleepSeconds) -}}
    {{- end -}}
    {{- if and (gt $preStopSleepSeconds 0) (gt $terminationGracePeriodSeconds 0) (ge $preStopSleepSeconds $terminationGracePeriodSeconds) -}}
      {{- fail (printf "services.%s.workload.preStopSleepSeconds (%d) must be < terminationGracePeriodSeconds (%d)" $key $preStopSleepSeconds $terminationGracePeriodSeconds) -}}
    {{- end -}}
    {{- if and $svc.podDisruptionBudget.enabled (ne $svc.workload.type "Deployment") -}}
      {{- fail (printf "services.%s.podDisruptionBudget.enabled requires workload.type: Deployment" $key) -}}
    {{- end -}}
    {{- if eq $svc.workload.type "Deployment" -}}
      {{- if and $svc.flagger $svc.flagger.enabled -}}
        {{- fail (printf "services.%s: flagger.enabled is not supported with workload.type: Deployment (the flagger Canary class targets Knative Services)" $key) -}}
      {{- end -}}
      {{- if not (has $svc.service.type (list "ClusterIP" "NodePort" "LoadBalancer")) -}}
        {{- fail (printf "services.%s.service.type must be one of ClusterIP|NodePort|LoadBalancer (got %v)" $key $svc.service.type) -}}
      {{- end -}}
      {{- include "ksvc.validate.requireInteger" (dict "value" $svc.service.port "path" (printf "services.%s.service.port" $key)) -}}
      {{- $servicePort := int $svc.service.port -}}
      {{- if or (lt $servicePort 1) (gt $servicePort 65535) -}}
        {{- fail (printf "services.%s.service.port must be between 1 and 65535 (got %d)" $key $servicePort) -}}
      {{- end -}}
      {{- if not (has $svc.service.sessionAffinity (list "None" "ClientIP")) -}}
        {{- fail (printf "services.%s.service.sessionAffinity must be one of None|ClientIP (got %v)" $key $svc.service.sessionAffinity) -}}
      {{- end -}}
      {{- include "ksvc.validate.requireInteger" (dict "value" $svc.service.sessionAffinityConfig.clientIP.timeoutSeconds "path" (printf "services.%s.service.sessionAffinityConfig.clientIP.timeoutSeconds" $key)) -}}
      {{- $sessionAffinityTimeout := int $svc.service.sessionAffinityConfig.clientIP.timeoutSeconds -}}
      {{- if or (lt $sessionAffinityTimeout 1) (gt $sessionAffinityTimeout 86400) -}}
        {{- fail (printf "services.%s.service.sessionAffinityConfig.clientIP.timeoutSeconds must be between 1 and 86400 (got %d)" $key $sessionAffinityTimeout) -}}
      {{- end -}}
      {{- if not (has $svc.service.externalTrafficPolicy (list "" "Cluster" "Local")) -}}
        {{- fail (printf "services.%s.service.externalTrafficPolicy must be one of \"\", Cluster, Local (got %v)" $key $svc.service.externalTrafficPolicy) -}}
      {{- end -}}
      {{- if and $svc.service.externalTrafficPolicy (eq $svc.service.type "ClusterIP") -}}
        {{- fail (printf "services.%s.service.externalTrafficPolicy (%v) requires service.type NodePort or LoadBalancer (got ClusterIP)" $key $svc.service.externalTrafficPolicy) -}}
      {{- end -}}
      {{- if $svc.podDisruptionBudget.enabled -}}
        {{- $pdbMin := $svc.podDisruptionBudget.minAvailable -}}
        {{- $pdbMax := $svc.podDisruptionBudget.maxUnavailable -}}
        {{- if and $pdbMin $pdbMax -}}
          {{- fail (printf "services.%s.podDisruptionBudget: minAvailable and maxUnavailable are mutually exclusive — set one of them to 0" $key) -}}
        {{- end -}}
        {{- if and (not $pdbMin) (not $pdbMax) -}}
          {{- fail (printf "services.%s.podDisruptionBudget: exactly one of minAvailable or maxUnavailable must be set when enabled" $key) -}}
        {{- end -}}
        {{- if and $pdbMin (not (kindIs "string" $pdbMin)) (gt (int $pdbMin) $replicas) -}}
          {{- fail (printf "services.%s.podDisruptionBudget.minAvailable (%d) must be <= workload.replicas (%d)" $key (int $pdbMin) $replicas) -}}
        {{- end -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}

  {{/* objectBuckets entry validation (runs after applyDefaults).
       Per-entry check order is fixed (storageClassName, key, bucketName) so the
       failure message is deterministic. */}}
  {{- if .Values.objectBuckets -}}
    {{- range $key, $bucket := .Values.objectBuckets -}}
      {{- if not $bucket.storageClassName -}}
        {{- fail (printf "objectBuckets.%s.storageClassName is required and must name an existing bucket StorageClass" $key) -}}
      {{- end -}}
      {{- if or (not (regexMatch "^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" $key)) (gt (len $key) 53) -}}
        {{- fail (printf "objectBuckets.%s must be a DNS-1123 label" $key) -}}
      {{- end -}}
      {{- if not (regexMatch "^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$" $bucket.bucketName) -}}
        {{- fail (printf "objectBuckets.%s.bucketName must be a valid S3 bucket name (3-63 chars, lowercase letters, digits, dots, hyphens)" $key) -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}

  {{/* object bucket notification validation */}}
  {{- $eventOrder := list "put" "post" "copy" "multipart" "delete" "delete-marker" -}}
  {{- $notificationTopics := dict -}}
  {{- if .Values.objectBuckets -}}
    {{- range $key, $bucket := .Values.objectBuckets -}}
      {{- $notifications := $bucket.notifications | default dict -}}
      {{- $events := $notifications.events | default dict -}}
      {{- if not $events -}}
        {{- $events = dict -}}
        {{- range $eventKey, $notification := $notifications -}}
          {{- if has $eventKey $eventOrder -}}
            {{- $_ := set $events $eventKey $notification -}}
          {{- end -}}
        {{- end -}}
      {{- end -}}
      {{- if kindIs "map" $events -}}
        {{- range $eventKey := $eventOrder -}}
          {{- $notification := index $events $eventKey | default dict -}}
          {{- if not (kindIs "map" $notification) -}}
            {{- fail (printf "objectBuckets.%s.notifications.events.%s must be a map" $key $eventKey) -}}
          {{- end -}}
          {{- if $notification.enabled -}}
            {{- if not $bucket.objectStore -}}
              {{- fail (printf "objectBuckets.%s.objectStore is required when notifications are enabled" $key) -}}
            {{- end -}}
            {{- if not $bucket.objectStore.name -}}
              {{- fail (printf "objectBuckets.%s.objectStore.name is required when notifications are enabled" $key) -}}
            {{- end -}}
            {{- if not $bucket.objectStore.namespace -}}
              {{- fail (printf "objectBuckets.%s.objectStore.namespace is required when notifications are enabled" $key) -}}
            {{- end -}}
            {{- if not $.Values.kafka.cluster.enabled -}}
              {{- fail (printf "objectBuckets.%s.notifications.events.%s requires kafka.cluster.enabled=true; notifications currently support only the chart-managed Kafka cluster" $key $eventKey) -}}
            {{- end -}}
            {{- $authType := $.Values.kafka.cluster.auth.type | default "none" -}}
            {{- $provider := $.Values.kafka.cluster.provider | default "strimzi" -}}
            {{- $clusterTLS := $.Values.kafka.cluster.tls.enabled -}}
            {{- $mechanism := $notification.mechanism | default "" -}}
            {{- $userRef := $notification.userSecretRef | default dict -}}
            {{- $passwordRef := $notification.passwordSecretRef | default dict -}}
            {{- $userName := $userRef.name | default "" -}}
            {{- $passwordName := $passwordRef.name | default "" -}}
            {{- $useSSL := $notification.useSSL | default false -}}
            {{- if eq $authType "none" -}}
              {{- if or $mechanism $userName $passwordName -}}
                {{- fail (printf "objectBuckets.%s.notifications.events.%s sets Kafka authentication fields but kafka.cluster.auth.type=none; enable SCRAM or remove mechanism/userSecretRef/passwordSecretRef" $key $eventKey) -}}
              {{- end -}}
            {{- else if eq $authType "scram" -}}
              {{- if not (has $mechanism (list "PLAIN" "SCRAM-SHA-256" "SCRAM-SHA-512")) -}}
                {{- fail (printf "objectBuckets.%s.notifications.events.%s.mechanism must be one of PLAIN, SCRAM-SHA-256, SCRAM-SHA-512 (got %v)" $key $eventKey $mechanism) -}}
              {{- end -}}
              {{- $managedUserRef := and (eq $userName (include "ksvc.objectBucketKafkaAuthSecretName" $)) (eq ($userRef.key | default "user") "user") -}}
              {{- $managedPasswordRef := and (eq $passwordName (include "ksvc.kafkaUserSecretName" $)) (eq ($passwordRef.key | default "password") "password") -}}
              {{- if and (ne $mechanism "SCRAM-SHA-512") (or $managedUserRef $managedPasswordRef) -}}
                {{- fail (printf "objectBuckets.%s.notifications.events.%s.mechanism=%s cannot use the managed Kafka user, which is SCRAM-SHA-512; set both userSecretRef and passwordSecretRef to custom Secrets or use SCRAM-SHA-512" $key $eventKey $mechanism) -}}
              {{- end -}}
              {{- if ne $managedUserRef $managedPasswordRef -}}
                {{- fail (printf "objectBuckets.%s.notifications.events.%s mixes custom Secret references with the managed Kafka user; set both userSecretRef and passwordSecretRef to custom Secrets or leave both unset to use the managed SCRAM-SHA-512 user" $key $eventKey) -}}
              {{- end -}}
              {{- if and (eq $provider "strimzi") (ne $mechanism "SCRAM-SHA-512") -}}
                {{- fail (printf "objectBuckets.%s.notifications.events.%s.mechanism=%s is not supported for the chart-managed Strimzi listener, which only accepts SCRAM-SHA-512; set mechanism=SCRAM-SHA-512 or use kafka.cluster.provider=redpanda with custom Secret references" $key $eventKey $mechanism) -}}
              {{- end -}}
            {{- end -}}
            {{- if $useSSL -}}
              {{- if not $clusterTLS -}}
                {{- fail (printf "objectBuckets.%s.notifications.events.%s.useSSL=true requires kafka.cluster.tls.enabled=true" $key $eventKey) -}}
              {{- end -}}
            {{- else if and $clusterTLS (eq $provider "redpanda") -}}
              {{- fail (printf "objectBuckets.%s.notifications.events.%s.useSSL=false is not supported for Redpanda with kafka.cluster.tls.enabled=true; Redpanda exposes only the TLS listener, so set useSSL=true" $key $eventKey) -}}
            {{- end -}}
            {{- if and $notification.disableVerifySSL (not $useSSL) -}}
              {{- fail (printf "objectBuckets.%s.notifications.events.%s.disableVerifySSL requires useSSL=true" $key $eventKey) -}}
            {{- end -}}
            {{- if and $.Values.kafka.cluster.tls.enabled $.Values.kafka.cluster.tls.certManager.clientAuth -}}
              {{- fail (printf "objectBuckets.%s.notifications.events.%s is not supported with kafka.cluster.tls.certManager.clientAuth=true; RGW needs a client certificate for mTLS" $key $eventKey) -}}
            {{- end -}}
            {{- if not $notification.sink -}}
              {{- fail (printf "objectBuckets.%s.notifications.events.%s.sink is required when the event is enabled" $key $eventKey) -}}
            {{- end -}}
            {{- $sinkSvc := index $.Values.services $notification.sink -}}
            {{- if not $sinkSvc -}}
              {{- fail (printf "objectBuckets.%s.notifications.events.%s.sink references '%s' which does not exist in the services map" $key $eventKey $notification.sink) -}}
            {{- end -}}
            {{- if eq $sinkSvc.workload.type "Deployment" -}}
              {{- fail (printf "objectBuckets.%s.notifications.events.%s.sink references '%s' which uses workload.type: Deployment — a plain Kubernetes Service is not a Knative-addressable sink" $key $eventKey $notification.sink) -}}
            {{- end -}}
            {{- if hasKey $notification "partitions" -}}
              {{- include "ksvc.validate.requireInteger" (dict "value" $notification.partitions "path" (printf "objectBuckets.%s.notifications.events.%s.partitions" $key $eventKey)) -}}
              {{- if lt (int $notification.partitions) 1 -}}
                {{- fail (printf "objectBuckets.%s.notifications.events.%s.partitions must be >= 1 (got %d)" $key $eventKey (int $notification.partitions)) -}}
              {{- end -}}
            {{- end -}}
            {{- include "ksvc.validate.requireInteger" (dict "value" $notification.consumers "path" (printf "objectBuckets.%s.notifications.events.%s.consumers" $key $eventKey)) -}}
            {{- if lt (int $notification.consumers) 1 -}}
              {{- fail (printf "objectBuckets.%s.notifications.events.%s.consumers must be >= 1 (got %d)" $key $eventKey (int $notification.consumers)) -}}
            {{- end -}}
            {{- if $notification.topicName -}}
              {{- if not (regexMatch "^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" $notification.topicName) -}}
                {{- fail (printf "objectBuckets.%s.notifications.events.%s.topicName must be a DNS-1123 label" $key $eventKey) -}}
              {{- end -}}
            {{- else -}}
              {{- $rawTemplate := $notification.topicNameTemplate | default "" | toString -}}
              {{- $templateRemainder := $rawTemplate | replace "{release}" "" | replace "{bucket}" "" | replace "{event}" "" | replace "{namespace}" "" -}}
              {{- if or (contains "{" $templateRemainder) (contains "}" $templateRemainder) -}}
                {{- fail (printf "objectBuckets.%s.notifications.events.%s.topicNameTemplate contains an unknown or unbalanced placeholder (allowed: {release}, {bucket}, {event}, {namespace}; got %q)" $key $eventKey $rawTemplate) -}}
              {{- end -}}
            {{- end -}}
            {{- $topicName := include "ksvc.objectBucketNotificationTopicName" (dict "root" $ "bucketKey" $key "eventKey" $eventKey) -}}
            {{- if or (contains "{" $topicName) (contains "}" $topicName) -}}
              {{- fail (printf "objectBuckets.%s.notifications.events.%s.topicNameTemplate contains an unknown placeholder (resolved: %s)" $key $eventKey $topicName) -}}
            {{- end -}}
            {{- if not (regexMatch "^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" $topicName) -}}
              {{- fail (printf "objectBuckets.%s.notifications.events.%s.topicNameTemplate resolves to %q, which must be a DNS-1123 label (lowercase letters, digits, and hyphens, starting and ending alphanumeric)" $key $eventKey $topicName) -}}
            {{- end -}}
            {{- if hasKey $notificationTopics $topicName -}}
              {{- fail (printf "objectBuckets.%s.notifications.events.%s derives Kafka topic %s, which is already used by another notification" $key $eventKey $topicName) -}}
            {{- end -}}
            {{- $notificationTopicPath := printf "objectBuckets.%s.notifications.events.%s.topicNameTemplate" $key $eventKey -}}
            {{- if $notification.topicName -}}
              {{- $notificationTopicPath = printf "objectBuckets.%s.notifications.events.%s.topicName" $key $eventKey -}}
            {{- end -}}
            {{- $_ := set $notificationTopics $topicName $notificationTopicPath -}}
            {{- $filter := $notification.filter | default dict -}}
            {{- $keyFilters := $filter.keyFilters | default list -}}
            {{- $seenKeyFilters := dict -}}
            {{- if $notification.prefix -}}
              {{- if not (kindIs "string" $notification.prefix) -}}
                {{- fail (printf "objectBuckets.%s.notifications.events.%s.prefix must be a string" $key $eventKey) -}}
              {{- end -}}
              {{- $_ := set $seenKeyFilters "prefix" true -}}
            {{- end -}}
            {{- if $notification.suffix -}}
              {{- if not (kindIs "string" $notification.suffix) -}}
                {{- fail (printf "objectBuckets.%s.notifications.events.%s.suffix must be a string" $key $eventKey) -}}
              {{- end -}}
              {{- $_ := set $seenKeyFilters "suffix" true -}}
            {{- end -}}
            {{- range $keyFilter := $keyFilters -}}
              {{- if not (kindIs "map" $keyFilter) -}}
                {{- fail (printf "objectBuckets.%s.notifications.events.%s.filter.keyFilters entries must be maps" $key $eventKey) -}}
              {{- end -}}
              {{- if not (has $keyFilter.name (list "prefix" "suffix" "regex")) -}}
                {{- fail (printf "objectBuckets.%s.notifications.events.%s.filter.keyFilters.name must be one of prefix, suffix, regex (got %v)" $key $eventKey $keyFilter.name) -}}
              {{- end -}}
              {{- if hasKey $seenKeyFilters $keyFilter.name -}}
                {{- fail (printf "objectBuckets.%s.notifications.events.%s.filter.keyFilters contains duplicate name %s (prefix/suffix shortcuts also count)" $key $eventKey $keyFilter.name) -}}
              {{- end -}}
              {{- $_ := set $seenKeyFilters $keyFilter.name true -}}
            {{- end -}}
          {{- end -}}
        {{- end -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}

  {{/* object bucket app binding validation */}}
  {{- range $svcKey, $svc := .Values.services -}}
    {{- $bindings := $svc.objectBuckets | default dict -}}
    {{- if kindIs "map" $bindings -}}
      {{- range $bucketKey, $binding := $bindings -}}
        {{- if not (kindIs "map" $binding) -}}
          {{- fail (printf "services.%s.objectBuckets.%s must be a map" $svcKey $bucketKey) -}}
        {{- end -}}
        {{- if not (hasKey $.Values.objectBuckets $bucketKey) -}}
          {{- fail (printf "services.%s.objectBuckets.%s references a bucket that is not defined in objectBuckets" $svcKey $bucketKey) -}}
        {{- end -}}
        {{- $mode := $binding.mode | default "envFrom" -}}
        {{- if not (has $mode (list "envFrom" "env")) -}}
          {{- fail (printf "services.%s.objectBuckets.%s.mode must be one of envFrom, env (got %v)" $svcKey $bucketKey $mode) -}}
        {{- end -}}
        {{- if $binding.configMapName -}}
          {{- if not (regexMatch "^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$" $binding.configMapName) -}}
            {{- fail (printf "services.%s.objectBuckets.%s.configMapName must be a valid Kubernetes name" $svcKey $bucketKey) -}}
          {{- end -}}
        {{- end -}}
        {{- if $binding.secretName -}}
          {{- if not (regexMatch "^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$" $binding.secretName) -}}
            {{- fail (printf "services.%s.objectBuckets.%s.secretName must be a valid Kubernetes name" $svcKey $bucketKey) -}}
          {{- end -}}
        {{- end -}}
        {{- $envNames := $binding.envNames | default dict -}}
        {{- $targets := 0 -}}
        {{- $seenTargets := dict -}}
        {{- range $field, $target := $envNames -}}
          {{- if $target -}}
            {{- $targets = add $targets 1 -}}
            {{- if not (regexMatch "^[A-Za-z_][A-Za-z0-9_]*$" $target) -}}
              {{- fail (printf "services.%s.objectBuckets.%s.envNames.%s must be a valid environment variable name (got %v)" $svcKey $bucketKey $field $target) -}}
            {{- end -}}
            {{- if hasKey $seenTargets $target -}}
              {{- fail (printf "services.%s.objectBuckets.%s.envNames contains duplicate target %s" $svcKey $bucketKey $target) -}}
            {{- end -}}
            {{- $_ := set $seenTargets $target true -}}
          {{- end -}}
        {{- end -}}
        {{- if and (eq $mode "env") (eq $targets 0) -}}
          {{- fail (printf "services.%s.objectBuckets.%s.envNames must set at least one variable name when mode=env" $svcKey $bucketKey) -}}
        {{- end -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}

  {{/* postgres backup validation */}}
  {{- if and .Values.postgres.enabled .Values.postgres.backup.enabled (not .Values.postgres.backup.objectStore.destinationPath) -}}
    {{- fail "postgres.backup.objectStore.destinationPath is required when postgres backup is enabled" -}}
  {{- end -}}
  {{- if and .Values.postgres.enabled .Values.postgres.backup.enabled (not .Values.postgres.backup.objectStore.endpointURL) -}}
    {{- fail "postgres.backup.objectStore.endpointURL is required when postgres backup is enabled" -}}
  {{- end -}}
  {{/* postgres backup bucketRef validation (defensive read: the key may not exist yet if todo 5 has not landed) */}}
  {{- $pgBucketRef := .Values.postgres.backup.objectStore.bucketRef | default "" -}}
  {{- if $pgBucketRef -}}
    {{- if and .Values.postgres.backup.enabled (not (hasKey .Values.objectBuckets $pgBucketRef)) -}}
      {{- fail (printf "postgres.backup.objectStore.bucketRef references '%s' which does not exist in objectBuckets" $pgBucketRef) -}}
    {{- end -}}
    {{- if not .Values.postgres.backup.enabled -}}
      {{- fail "postgres.backup.objectStore.bucketRef is set but postgres.backup.enabled is false" -}}
    {{- end -}}
  {{- end -}}

  {{/* postgres instance count validation */}}
  {{- if .Values.postgres.enabled -}}
    {{- include "ksvc.validate.requireInteger" (dict "value" .Values.postgres.instances "path" "postgres.instances") -}}
    {{- $pgInstances := int .Values.postgres.instances -}}
    {{- if or (lt $pgInstances 1) (gt $pgInstances 16) -}}
      {{- fail (printf "postgres.instances must be >= 1 and <= 16 (got %d)" $pgInstances) -}}
    {{- end -}}
    {{- if .Values.postgres.pooler.enabled -}}
      {{- include "ksvc.validate.requireInteger" (dict "value" .Values.postgres.pooler.instances "path" "postgres.pooler.instances") -}}
      {{- $poolerInstances := int .Values.postgres.pooler.instances -}}
      {{- if lt $poolerInstances 1 -}}
        {{- fail (printf "postgres.pooler.instances must be >= 1 (got %d)" $poolerInstances) -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}

  {{- /* kafka broker, source, publish topic, and trigger validation */ -}}
  {{- $hasBroker := and .Values.kafka .Values.kafka.broker .Values.kafka.broker.enabled -}}
  {{- $cluster := .Values.kafka.cluster | default dict -}}
  {{- $publishTopics := dict -}}
  {{- if and .Values.kafka (hasKey .Values.kafka "topics") -}}
    {{- $publishTopics = .Values.kafka.topics -}}
    {{- if not (kindIs "map" $publishTopics) -}}
      {{- fail (printf "kafka.topics must be a map (got %v)" $publishTopics) -}}
    {{- end -}}
  {{- end -}}
  {{- if and (gt (len $publishTopics) 0) (not $cluster.enabled) -}}
    {{- fail "kafka.topics requires kafka.cluster.enabled=true" -}}
  {{- end -}}
  {{- if $cluster.enabled -}}
    {{- if not (has $cluster.provider (list "strimzi" "redpanda")) -}}
      {{- fail (printf "kafka.cluster.provider must be one of strimzi, redpanda (got %v)" $cluster.provider) -}}
    {{- end -}}
    {{- include "ksvc.validate.requireInteger" (dict "value" $cluster.replicas "path" "kafka.cluster.replicas") -}}
    {{- $clusterReplicas := int $cluster.replicas -}}
    {{- if or (lt $clusterReplicas 1) (gt $clusterReplicas 16) -}}
      {{- fail (printf "kafka.cluster.replicas must be >= 1 and <= 16 (got %d)" $clusterReplicas) -}}
    {{- end -}}
    {{- if and $cluster.name (gt (len $cluster.name) 47) -}}
      {{- fail (printf "kafka.cluster.name must be <= 47 characters so derived Service names stay <= 63 (got %d)" (len $cluster.name)) -}}
    {{- end -}}
    {{- if and $cluster.name (not (regexMatch "^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" $cluster.name)) -}}
      {{- fail (printf "kafka.cluster.name must be a DNS-1123 label (got %v)" $cluster.name) -}}
    {{- end -}}
    {{- if not (has $cluster.auth.type (list "none" "scram")) -}}
      {{- fail (printf "kafka.cluster.auth.type must be one of none, scram (got %v)" $cluster.auth.type) -}}
    {{- end -}}
    {{- if and $cluster.auth.username (not (regexMatch "^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" $cluster.auth.username)) -}}
      {{- fail (printf "kafka.cluster.auth.username must be a DNS-1123 label (got %v)" $cluster.auth.username) -}}
    {{- end -}}
    {{- $clusterCM := $cluster.tls.certManager | default dict -}}
    {{- if $clusterCM.clientAuth -}}
      {{- if not $cluster.tls.enabled -}}
        {{- fail "kafka.cluster.tls.certManager.clientAuth requires kafka.cluster.tls.enabled=true" -}}
      {{- end -}}
      {{- if not $clusterCM.enabled -}}
        {{- fail "kafka.cluster.tls.certManager.clientAuth requires kafka.cluster.tls.certManager.enabled=true — the client certificate is issued by the chart-managed cert-manager chain" -}}
      {{- end -}}
      {{- if and (eq $cluster.provider "strimzi") (eq $cluster.auth.type "scram") -}}
        {{- fail "kafka.cluster.tls.certManager.clientAuth is not supported with kafka.cluster.provider=strimzi and kafka.cluster.auth.type=scram — Strimzi listeners use SCRAM-SHA-512 authentication, not mTLS" -}}
      {{- end -}}
    {{- end -}}
    {{- if and $clusterCM.enabled (not $cluster.tls.enabled) -}}
      {{- fail "kafka.cluster.tls.certManager.enabled requires kafka.cluster.tls.enabled=true" -}}
    {{- end -}}
    {{- include "ksvc.validate.requireInteger" (dict "value" $cluster.topics.partitions "path" "kafka.cluster.topics.partitions") -}}
    {{- if lt (int $cluster.topics.partitions) 1 -}}
      {{- fail (printf "kafka.cluster.topics.partitions must be >= 1 (got %d)" (int $cluster.topics.partitions)) -}}
    {{- end -}}
    {{- if and (eq $cluster.provider "redpanda") (eq $cluster.auth.type "scram") (not $cluster.redpanda.sasl.secretRef) -}}
      {{- fail "kafka.cluster.redpanda.sasl.secretRef is required when kafka.cluster.auth.type=scram for Redpanda — provide a superuser Secret in users.txt format" -}}
    {{- end -}}
    {{- if $cluster.topics.create -}}
      {{- if eq $cluster.provider "redpanda" -}}
        {{- $redpandaExtra := $cluster.redpanda.extraClusterSpec | default dict -}}
        {{- $autoCreateTopics := dig "config" "cluster" "auto_create_topics_enabled" false $redpandaExtra -}}
        {{- if eq (lower (toString $autoCreateTopics)) "true" -}}
          {{- fail "kafka.cluster.redpanda.extraClusterSpec.config.cluster.auto_create_topics_enabled must not be true when kafka.cluster.topics.create=true — the chart owns the managed topic lifecycle. Remove the auto-create override (recommended), or set kafka.cluster.topics.create=false and manage topics outside the chart" -}}
        {{- end -}}
      {{- else -}}
        {{- $strimziExtra := $cluster.strimzi.extraSpec | default dict -}}
        {{- $autoCreateTopics := dig "kafka" "config" "auto.create.topics.enable" false $strimziExtra -}}
        {{- if eq (lower (toString $autoCreateTopics)) "true" -}}
          {{- fail "kafka.cluster.strimzi.extraSpec.kafka.config[\"auto.create.topics.enable\"] must not be true when kafka.cluster.topics.create=true — the chart owns the managed topic lifecycle. Remove the auto-create override (recommended), or set kafka.cluster.topics.create=false and manage topics outside the chart" -}}
        {{- end -}}
      {{- end -}}
    {{- end -}}
    {{- if and $hasBroker (or (eq $cluster.auth.type "scram") $cluster.tls.enabled) (not .Values.kafka.broker.config.authSecretName) -}}
      {{- fail "kafka.broker.config.authSecretName is required when kafka.broker.enabled=true and the managed cluster uses SCRAM or TLS — the Broker needs a Secret with sasl.mechanism, user, password, security.protocol (and ca.crt for TLS)" -}}
    {{- end -}}
    {{- $topicOwners := dict -}}
    {{- range $key, $source := .Values.kafka.sources -}}
      {{- $rawTopic := toString $source.topic -}}
      {{- $normalized := $rawTopic -}}
      {{- if eq $cluster.provider "redpanda" -}}
        {{- if not (regexMatch "^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$" $source.topic) -}}
          {{- fail (printf "kafka.sources.%s.topic must be a DNS-1123 subdomain for Redpanda (got %v)" $key $source.topic) -}}
        {{- end -}}
      {{- else -}}
        {{- $normalized = include "ksvc.kafkaTopicName" $source.topic -}}
      {{- end -}}
      {{- $path := printf "kafka.sources.%s.topic" $key -}}
      {{- $isSyntheticSource := and (kindIs "map" $source) (eq (index $source "_ksvcSyntheticNotificationSource" | default false) true) -}}
      {{- if $isSyntheticSource -}}
        {{- $path = index $notificationTopics $rawTopic | default $path -}}
      {{- end -}}
      {{- if hasKey $topicOwners $normalized -}}
        {{- $existing := index $topicOwners $normalized -}}
        {{- if ne $existing.raw $rawTopic -}}
          {{- if and (hasPrefix "kafka.sources." $existing.path) (hasPrefix "kafka.sources." $path) -}}
            {{- fail (printf "kafka.sources.%s.topic sanitizes to '%s', which collides with topic '%s'" $key $normalized $existing.raw) -}}
          {{- else -}}
            {{- fail (printf "Kafka topic collision: %s ('%s') and %s ('%s') both resolve to KafkaTopic name '%s'; use distinct topic names" $existing.path $existing.raw $path $rawTopic $normalized) -}}
          {{- end -}}
        {{- end -}}
      {{- else -}}
        {{- $_ := set $topicOwners $normalized (dict "raw" $rawTopic "path" $path) -}}
      {{- end -}}
    {{- end -}}
    {{- range $rawTopic, $path := $notificationTopics -}}
      {{- $normalized := $rawTopic -}}
      {{- if ne $cluster.provider "redpanda" -}}
        {{- $normalized = include "ksvc.kafkaTopicName" $rawTopic -}}
      {{- end -}}
      {{- if hasKey $topicOwners $normalized -}}
        {{- $existing := index $topicOwners $normalized -}}
        {{- if ne $existing.raw $rawTopic -}}
          {{- fail (printf "Kafka topic collision: %s ('%s') and %s ('%s') both resolve to KafkaTopic name '%s'; use distinct topic names" $existing.path $existing.raw $path $rawTopic $normalized) -}}
        {{- end -}}
      {{- else -}}
        {{- $_ := set $topicOwners $normalized (dict "raw" $rawTopic "path" $path) -}}
      {{- end -}}
    {{- end -}}
    {{- /* Published topics may overlap a source/notification topic (ACLs are
         unioned and topic CRs deduplicated), but distinct raw topics must not
         collide on their rendered metadata name (notably Strimzi sanitization). */ -}}
    {{- $derivedTopics := dict -}}
    {{- range $key, $source := .Values.kafka.sources -}}
      {{- $isSyntheticSource := and (kindIs "map" $source) (eq (index $source "_ksvcSyntheticNotificationSource" | default false) true) -}}
      {{- if and $source.topic (not $isSyntheticSource) -}}
        {{- $sanitized := $source.topic -}}
        {{- if ne $cluster.provider "redpanda" -}}
          {{- $sanitized = include "ksvc.kafkaTopicName" $source.topic -}}
        {{- end -}}
        {{- if not (hasKey $derivedTopics $sanitized) -}}
          {{- $_ := set $derivedTopics $sanitized (dict "raw" $source.topic "path" (printf "kafka.sources.%s.topic" $key)) -}}
        {{- end -}}
      {{- end -}}
    {{- end -}}
    {{- range $raw, $path := $notificationTopics -}}
      {{- $sanitized := $raw -}}
      {{- if ne $cluster.provider "redpanda" -}}
        {{- $sanitized = include "ksvc.kafkaTopicName" $raw -}}
      {{- end -}}
      {{- if not (hasKey $derivedTopics $sanitized) -}}
        {{- $_ := set $derivedTopics $sanitized (dict "raw" $raw "path" $path) -}}
      {{- end -}}
    {{- end -}}
    {{- $publishRawTopics := dict -}}
    {{- $publishSanitized := dict -}}
    {{- range $key, $entry := $publishTopics -}}
      {{- if or (gt (len $key) 63) (not (regexMatch "^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" $key)) -}}
        {{- fail (printf "kafka.topics.%s must be a DNS-1123 label" $key) -}}
      {{- end -}}
      {{- if not (kindIs "map" $entry) -}}
        {{- fail (printf "kafka.topics.%s must be a map (got %v)" $key $entry) -}}
      {{- end -}}
      {{- if not (kindIs "string" $entry.topic) -}}
        {{- fail (printf "kafka.topics.%s.topic must be a string (got %v)" $key $entry.topic) -}}
      {{- end -}}
      {{- $topic := $entry.topic -}}
      {{- if gt (len $topic) 249 -}}
        {{- fail (printf "kafka.topics.%s.topic is %d characters; Kafka topic names must be <= 249 characters" $key (len $topic)) -}}
      {{- end -}}
      {{- $sanitized := $topic -}}
      {{- if eq $cluster.provider "redpanda" -}}
        {{- if not (include "ksvc.validate.dns1123Subdomain" $topic) -}}
          {{- fail (printf "kafka.topics.%s.topic must be a DNS-1123 subdomain for Redpanda (got %v)" $key $topic) -}}
        {{- end -}}
      {{- else -}}
        {{- if not (include "ksvc.validate.kafkaTopicName" $topic) -}}
          {{- fail (printf "kafka.topics.%s.topic must be a valid Kafka topic name for Strimzi (allowed: ASCII letters, digits, '.', '_', '-'; cannot be '.' or '..') (got %v)" $key $topic) -}}
        {{- end -}}
        {{- $sanitized = include "ksvc.kafkaTopicName" $topic -}}
        {{- if not (include "ksvc.validate.dns1123Subdomain" $sanitized) -}}
          {{- fail (printf "kafka.topics.%s.topic must sanitize to a DNS-1123 subdomain for Strimzi (got %v)" $key $topic) -}}
        {{- end -}}
      {{- end -}}
      {{- include "ksvc.validate.requireInteger" (dict "value" $entry.partitions "path" (printf "kafka.topics.%s.partitions" $key)) -}}
      {{- $partitions := int $entry.partitions -}}
      {{- if lt $partitions 1 -}}
        {{- fail (printf "kafka.topics.%s.partitions must be >= 1 (got %d)" $key $partitions) -}}
      {{- end -}}
      {{- include "ksvc.validate.requireInteger" (dict "value" $entry.replicationFactor "path" (printf "kafka.topics.%s.replicationFactor" $key)) -}}
      {{- $replicationFactor := int $entry.replicationFactor -}}
      {{- if or (lt $replicationFactor 1) (gt $replicationFactor 16) -}}
        {{- fail (printf "kafka.topics.%s.replicationFactor must be >= 1 and <= 16 (got %d)" $key $replicationFactor) -}}
      {{- end -}}
      {{- if eq $cluster.provider "strimzi" -}}
        {{- $effectiveReplicationFactor := int (include "ksvc.kafkaTopicReplicationFactorFor" (dict "root" $ "replicationFactor" $replicationFactor)) -}}
        {{- $minInSyncReplicas := int (include "ksvc.kafkaEffectiveMinInSyncReplicas" $) -}}
        {{- if lt $effectiveReplicationFactor $minInSyncReplicas -}}
          {{- fail (printf "kafka.topics.%s.replicationFactor=%d is below the managed Strimzi cluster's min.insync.replicas=%d (after clamping to %d); increase replicationFactor to at least %d or increase kafka.cluster.replicas" $key $replicationFactor $minInSyncReplicas $effectiveReplicationFactor $minInSyncReplicas) -}}
        {{- end -}}
      {{- end -}}
      {{- if hasKey $publishRawTopics $topic -}}
        {{- fail (printf "kafka.topics.%s resolves to Kafka topic %s, which is already declared by kafka.topics.%s" $key $topic (index $publishRawTopics $topic)) -}}
      {{- end -}}
      {{- if hasKey $publishSanitized $sanitized -}}
        {{- $existing := index $publishSanitized $sanitized -}}
        {{- if ne (index $existing "raw") $topic -}}
          {{- fail (printf "kafka.topics.%s.topic sanitizes to '%s', which collides with kafka.topics.%s topic '%s'" $key $sanitized (index $existing "key") (index $existing "raw")) -}}
        {{- end -}}
      {{- end -}}
      {{- if hasKey $derivedTopics $sanitized -}}
        {{- $existing := index $derivedTopics $sanitized -}}
        {{- if ne (index $existing "raw") $topic -}}
          {{- fail (printf "kafka.topics.%s.topic sanitizes to '%s', which collides with %s '%s'" $key $sanitized (index $existing "path") (index $existing "raw")) -}}
        {{- end -}}
      {{- end -}}
      {{- $_ := set $publishRawTopics $topic $key -}}
      {{- $_ := set $publishSanitized $sanitized (dict "key" $key "raw" $topic) -}}
    {{- end -}}
  {{- end -}}
  {{- if $hasBroker -}}
    {{- if not (kindIs "map" .Values.kafka.broker.config) -}}
      {{- fail "kafka.broker.config must be a map" -}}
    {{- end -}}
    {{- if not .Values.kafka.broker.config.bootstrapServers -}}
      {{- fail "kafka.broker.config.bootstrapServers must contain at least one server when kafka.broker.enabled=true" -}}
    {{- end -}}
    {{- if .Values.kafka.broker.delivery.deadLetterSink.enabled -}}
      {{- if and (not .Values.kafka.broker.delivery.deadLetterSink.uri) (not .Values.kafka.broker.delivery.deadLetterSink.ref.name) -}}
        {{- fail "kafka.broker.delivery.deadLetterSink requires either uri or ref.name when enabled" -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}

  {{- /* kafka schema registry validation (external/existing registry) */ -}}
  {{- $schemaRegistry := .Values.kafka.schemaRegistry | default dict -}}
  {{- if $schemaRegistry.enabled -}}
    {{- $compatibilities := list "BACKWARD" "BACKWARD_TRANSITIVE" "FORWARD" "FORWARD_TRANSITIVE" "FULL" "FULL_TRANSITIVE" "NONE" -}}
    {{- $compatibility := $schemaRegistry.compatibility | default "" | toString -}}
    {{- if not (has $compatibility $compatibilities) -}}
      {{- fail (printf "kafka.schemaRegistry.compatibility must be one of BACKWARD, BACKWARD_TRANSITIVE, FORWARD, FORWARD_TRANSITIVE, FULL, FULL_TRANSITIVE, NONE (got %v)" $schemaRegistry.compatibility) -}}
    {{- end -}}
    {{- $endpoint := $schemaRegistry.endpoint | default "" | toString | trim -}}
    {{- if not $endpoint -}}
      {{- fail "kafka.schemaRegistry.endpoint is required when kafka.schemaRegistry.enabled=true — provide an http(s) URL for the existing schema registry" -}}
    {{- end -}}
    {{- if not (regexMatch "(?i)^https?://(\\[[0-9A-Fa-f:.]+\\]|[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?)(:[0-9]{1,5})?([/?#][^ \t]*)?$" $endpoint) -}}
      {{- fail (printf "kafka.schemaRegistry.endpoint must be a valid http(s) URL with a host (got %v)" $schemaRegistry.endpoint) -}}
    {{- end -}}
    {{- $authority := regexFind "(?i)^https?://(\\[[0-9A-Fa-f:.]+\\]|[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?)(:[0-9]{1,5})?" $endpoint -}}
    {{- $portMatch := regexFind ":[0-9]+$" $authority -}}
    {{- if $portMatch -}}
      {{- $port := int (trimPrefix ":" $portMatch) -}}
      {{- if or (lt $port 1) (gt $port 65535) -}}
        {{- fail (printf "kafka.schemaRegistry.endpoint must be a valid http(s) URL with a host (got %v)" $schemaRegistry.endpoint) -}}
      {{- end -}}
    {{- end -}}
    {{- $srAuth := $schemaRegistry.auth | default dict -}}
    {{- if $srAuth.enabled -}}
      {{- $authSecretName := $srAuth.existingSecret.name | default "" | toString -}}
      {{- if not $authSecretName -}}
        {{- fail "kafka.schemaRegistry.auth.existingSecret.name is required when kafka.schemaRegistry.auth.enabled=true — reference an existing Secret (inline credentials are not supported)" -}}
      {{- end -}}
      {{- include "ksvc.validate.secretName" (dict "value" $authSecretName "path" "kafka.schemaRegistry.auth.existingSecret.name") -}}
      {{- $tokenKey := $srAuth.tokenKey | default "" | toString -}}
      {{- if not $tokenKey -}}
        {{- fail "kafka.schemaRegistry.auth.tokenKey is required and must be non-empty when kafka.schemaRegistry.auth.enabled=true" -}}
      {{- end -}}
      {{- include "ksvc.validate.secretKey" (dict "value" $tokenKey "path" "kafka.schemaRegistry.auth.tokenKey") -}}
    {{- end -}}
    {{- $srTls := $schemaRegistry.tls | default dict -}}
    {{- if $srTls.enabled -}}
      {{- $caCertSecret := $srTls.caCertSecret | default "" | toString -}}
      {{- $certSecret := $srTls.certSecret | default "" | toString -}}
      {{- $keySecret := $srTls.keySecret | default "" | toString -}}
      {{- if and $certSecret (not $keySecret) -}}
        {{- fail "kafka.schemaRegistry.tls.certSecret and kafka.schemaRegistry.tls.keySecret must be provided together as a client certificate/key pair" -}}
      {{- end -}}
      {{- if and $keySecret (not $certSecret) -}}
        {{- fail "kafka.schemaRegistry.tls.certSecret and kafka.schemaRegistry.tls.keySecret must be provided together as a client certificate/key pair" -}}
      {{- end -}}
      {{- if $caCertSecret -}}
        {{- include "ksvc.validate.secretName" (dict "value" $caCertSecret "path" "kafka.schemaRegistry.tls.caCertSecret") -}}
        {{- $caCertKey := $srTls.caCertKey | default "" | toString -}}
        {{- if not $caCertKey -}}
          {{- fail "kafka.schemaRegistry.tls.caCertKey is required when kafka.schemaRegistry.tls.caCertSecret is set" -}}
        {{- end -}}
        {{- include "ksvc.validate.secretKey" (dict "value" $caCertKey "path" "kafka.schemaRegistry.tls.caCertKey") -}}
      {{- end -}}
      {{- if and $certSecret $keySecret -}}
        {{- include "ksvc.validate.secretName" (dict "value" $certSecret "path" "kafka.schemaRegistry.tls.certSecret") -}}
        {{- include "ksvc.validate.secretName" (dict "value" $keySecret "path" "kafka.schemaRegistry.tls.keySecret") -}}
        {{- $certKey := $srTls.certKey | default "" | toString -}}
        {{- if not $certKey -}}
          {{- fail "kafka.schemaRegistry.tls.certKey is required when kafka.schemaRegistry.tls.certSecret is set" -}}
        {{- end -}}
        {{- $keyKey := $srTls.keyKey | default "" | toString -}}
        {{- if not $keyKey -}}
          {{- fail "kafka.schemaRegistry.tls.keyKey is required when kafka.schemaRegistry.tls.keySecret is set" -}}
        {{- end -}}
        {{- include "ksvc.validate.secretKey" (dict "value" $certKey "path" "kafka.schemaRegistry.tls.certKey") -}}
        {{- include "ksvc.validate.secretKey" (dict "value" $keyKey "path" "kafka.schemaRegistry.tls.keyKey") -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}

  {{- /* kafka source sink and annotations validation */ -}}
  {{- if and .Values.kafka .Values.kafka.sources -}}
    {{- range $key, $source := .Values.kafka.sources -}}
      {{- /* annotations render directly into metadata.annotations, so require a string-to-string map */ -}}
      {{- $annotations := $source.annotations -}}
      {{- if not (kindIs "map" $annotations) -}}
        {{- fail (printf "kafka.sources.%s.annotations must be a map (got %v)" $key $annotations) -}}
      {{- end -}}
      {{- range $annotationKey, $annotationValue := $annotations -}}
        {{- if not (kindIs "string" $annotationKey) -}}
          {{- fail (printf "kafka.sources.%s.annotations keys must be strings (got %v)" $key $annotationKey) -}}
        {{- end -}}
        {{- if not (kindIs "string" $annotationValue) -}}
          {{- fail (printf "kafka.sources.%s.annotations.%s must be a string (got %v)" $key $annotationKey $annotationValue) -}}
        {{- end -}}
      {{- end -}}
      {{- if hasKey $source "partitions" -}}
        {{- include "ksvc.validate.requireInteger" (dict "value" $source.partitions "path" (printf "kafka.sources.%s.partitions" $key)) -}}
        {{- if lt (int $source.partitions) 1 -}}
          {{- fail (printf "kafka.sources.%s.partitions must be >= 1 (got %d)" $key (int $source.partitions)) -}}
        {{- end -}}
      {{- end -}}
      {{- $sourceHasBroker := and $hasBroker (not $source.bypassBroker) -}}
      {{- if $sourceHasBroker -}}
        {{- if $source.sink -}}
          {{- fail (printf "kafka.sources.%s.sink must not be set when kafka.broker.enabled=true — sources sink to the broker; remove sink or disable the broker" $key) -}}
        {{- end -}}
      {{- else -}}
        {{- if not $source.sink -}}
          {{- fail (printf "kafka.sources.%s.sink is required and must reference a key in the services map" $key) -}}
        {{- end -}}
        {{- if not (hasKey $.Values.services $source.sink) -}}
          {{- fail (printf "kafka.sources.%s.sink references '%s' which does not exist in the services map" $key $source.sink) -}}
        {{- end -}}
        {{/* a Deployment-backed service exposes no Knative addressable, so it cannot be a Kafka sink */}}
        {{- if eq (index $.Values.services $source.sink).workload.type "Deployment" -}}
          {{- fail (printf "kafka.sources.%s.sink references '%s' which uses workload.type: Deployment — a plain Kubernetes Service is not a Knative-addressable sink; point the sink at a Knative service" $key $source.sink) -}}
        {{- end -}}
      {{- end -}}
      {{/* DLQ scaling validation (only when the DLQ is enabled) */}}
      {{- if and $source.dlq $source.dlq.enabled -}}
        {{- if not (kindIs "map" $source.dlq.scaling) -}}
          {{- fail (printf "kafka.sources.%s.dlq.scaling must be a map (got %v)" $key $source.dlq.scaling) -}}
        {{- end -}}
        {{- include "ksvc.validate.requireInteger" (dict "value" $source.dlq.scaling.minScale "path" (printf "kafka.sources.%s.dlq.scaling.minScale" $key)) -}}
        {{- $dlqMinScale := int $source.dlq.scaling.minScale -}}
        {{- include "ksvc.validate.requireInteger" (dict "value" $source.dlq.scaling.maxScale "path" (printf "kafka.sources.%s.dlq.scaling.maxScale" $key)) -}}
        {{- $dlqMaxScale := int $source.dlq.scaling.maxScale -}}
        {{- if lt $dlqMinScale 0 -}}
          {{- fail (printf "kafka.sources.%s.dlq.scaling.minScale must be >= 0 (got %d)" $key $dlqMinScale) -}}
        {{- end -}}
        {{- if lt $dlqMaxScale 1 -}}
          {{- fail (printf "kafka.sources.%s.dlq.scaling.maxScale must be >= 1 (got %d)" $key $dlqMaxScale) -}}
        {{- end -}}
        {{- if gt $dlqMinScale $dlqMaxScale -}}
          {{- fail (printf "kafka.sources.%s.dlq.scaling: minScale (%d) must be <= maxScale (%d)" $key $dlqMinScale $dlqMaxScale) -}}
        {{- end -}}
      {{- end -}}
      {{/* KafkaSource TLS/SASL validation */}}
      {{- $net := $source.net | default dict -}}
      {{- $tls := $net.tls | default dict -}}
      {{- $sasl := $net.sasl | default dict -}}
      {{- $managed := and $.Values.kafka $.Values.kafka.cluster $.Values.kafka.cluster.enabled -}}
      {{- if $managed -}}
        {{- if and (eq $cluster.auth.type "scram") (not $sasl.enabled) -}}
          {{- fail (printf "kafka.sources.%s.net.sasl.enabled must be true when kafka.cluster.auth.type=scram" $key) -}}
        {{- end -}}
        {{- if and $cluster.tls.enabled (not $tls.enabled) -}}
          {{- fail (printf "kafka.sources.%s.net.tls.enabled must be true when kafka.cluster.tls.enabled=true" $key) -}}
        {{- end -}}
        {{- if and $sasl.enabled (ne $cluster.auth.type "scram") -}}
          {{- fail (printf "kafka.sources.%s.net.sasl.enabled requires kafka.cluster.auth.type=scram" $key) -}}
        {{- end -}}
      {{- end -}}
      {{- if $tls.enabled -}}
        {{- if and (not $tls.caCertSecret) (not $managed) -}}
          {{- fail (printf "kafka.sources.%s.net.tls.caCertSecret is required when net.tls.enabled=true and kafka.cluster is not enabled" $key) -}}
        {{- end -}}
        {{- if or (and $tls.certSecret (not $tls.keySecret)) (and $tls.keySecret (not $tls.certSecret)) -}}
          {{- fail (printf "kafka.sources.%s.net.tls requires both certSecret and keySecret for mTLS, or neither for server-authenticated TLS" $key) -}}
        {{- end -}}
      {{- end -}}
      {{- if $sasl.enabled -}}
        {{- $mechanisms := list "PLAIN" "SCRAM-SHA-256" "SCRAM-SHA-512" -}}
        {{- if not (has $sasl.mechanism $mechanisms) -}}
          {{- fail (printf "kafka.sources.%s.net.sasl.mechanism must be one of PLAIN, SCRAM-SHA-256, SCRAM-SHA-512 (got %v)" $key $sasl.mechanism) -}}
        {{- end -}}
        {{- if not $managed -}}
          {{- if not $sasl.userSecret -}}
            {{- fail (printf "kafka.sources.%s.net.sasl.userSecret is required for external SASL; set kafka.cluster.enabled=true for managed credentials" $key) -}}
          {{- end -}}
          {{- if not $sasl.passwordSecret -}}
            {{- fail (printf "kafka.sources.%s.net.sasl.passwordSecret is required for external SASL; set kafka.cluster.enabled=true for managed credentials" $key) -}}
          {{- end -}}
        {{- end -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}

  {{- /* kafka trigger validation */ -}}
  {{- if and .Values.kafka .Values.kafka.triggers -}}
    {{- if not $hasBroker -}}
      {{- fail "kafka.triggers requires kafka.broker.enabled=true — triggers route events from the broker to services" -}}
    {{- end -}}
    {{- range $key, $trigger := .Values.kafka.triggers -}}
      {{- if not $trigger.subscriber -}}
        {{- fail (printf "kafka.triggers.%s.subscriber is required and must reference a key in the services map" $key) -}}
      {{- end -}}
      {{- if not (hasKey $.Values.services $trigger.subscriber) -}}
        {{- fail (printf "kafka.triggers.%s.subscriber references '%s' which does not exist in the services map" $key $trigger.subscriber) -}}
      {{- end -}}
      {{- if eq (index $.Values.services $trigger.subscriber).workload.type "Deployment" -}}
        {{- fail (printf "kafka.triggers.%s.subscriber references '%s' which uses workload.type: Deployment — a plain Kubernetes Service is not a Knative-addressable subscriber; point the subscriber at a Knative service" $key $trigger.subscriber) -}}
      {{- end -}}
      {{- if and $trigger.dlq $trigger.dlq.enabled -}}
        {{- if not (kindIs "map" $trigger.dlq.scaling) -}}
          {{- fail (printf "kafka.triggers.%s.dlq.scaling must be a map (got %v)" $key $trigger.dlq.scaling) -}}
        {{- end -}}
        {{- include "ksvc.validate.requireInteger" (dict "value" $trigger.dlq.scaling.minScale "path" (printf "kafka.triggers.%s.dlq.scaling.minScale" $key)) -}}
        {{- $dlqMinScale := int $trigger.dlq.scaling.minScale -}}
        {{- include "ksvc.validate.requireInteger" (dict "value" $trigger.dlq.scaling.maxScale "path" (printf "kafka.triggers.%s.dlq.scaling.maxScale" $key)) -}}
        {{- $dlqMaxScale := int $trigger.dlq.scaling.maxScale -}}
        {{- if lt $dlqMinScale 0 -}}
          {{- fail (printf "kafka.triggers.%s.dlq.scaling.minScale must be >= 0 (got %d)" $key $dlqMinScale) -}}
        {{- end -}}
        {{- if lt $dlqMaxScale 1 -}}
          {{- fail (printf "kafka.triggers.%s.dlq.scaling.maxScale must be >= 1 (got %d)" $key $dlqMaxScale) -}}
        {{- end -}}
        {{- if gt $dlqMinScale $dlqMaxScale -}}
          {{- fail (printf "kafka.triggers.%s.dlq.scaling: minScale (%d) must be <= maxScale (%d)" $key $dlqMinScale $dlqMaxScale) -}}
        {{- end -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}

  {{/* kafka service binding validation */}}
  {{- include "ksvc.validate.kafkaBindings" . -}}

  {{/* pingsource validation: sink, schedule/timezone, ceOverrides, and map key */}}
  {{- if .Values.pingsources -}}
    {{- range $key, $source := .Values.pingsources -}}
      {{- if $hasBroker -}}
        {{- if $source.sink -}}
          {{- fail (printf "pingsources.%s.sink must not be set when kafka.broker.enabled=true — pingsources sink to the broker; remove sink or disable the broker" $key) -}}
        {{- end -}}
      {{- else -}}
        {{- if not $source.sink -}}
          {{- fail (printf "pingsources.%s.sink is required and must reference a key in the services map" $key) -}}
        {{- end -}}
        {{- if not (hasKey $.Values.services $source.sink) -}}
          {{- fail (printf "pingsources.%s.sink references '%s' which does not exist in the services map" $key $source.sink) -}}
        {{- end -}}
        {{/* a Deployment-backed service exposes no Knative addressable, so it cannot be a PingSource sink */}}
        {{- if eq (index $.Values.services $source.sink).workload.type "Deployment" -}}
          {{- fail (printf "pingsources.%s.sink references '%s' which uses workload.type: Deployment — a plain Kubernetes Service is not a Knative-addressable sink; point the sink at a Knative service" $key $source.sink) -}}
        {{- end -}}
      {{- end -}}
      {{- if not $source.schedule -}}
        {{- fail (printf "pingsources.%s.schedule is required" $key) -}}
      {{- end -}}
      {{- if not $source.timezone -}}
        {{- fail (printf "pingsources.%s.timezone is required" $key) -}}
      {{- end -}}
      {{- if and $source.ceOverrides (kindIs "map" $source.ceOverrides) (hasKey $source.ceOverrides "extensions") -}}
        {{- if not (kindIs "map" $source.ceOverrides.extensions) -}}
          {{- fail (printf "pingsources.%s.ceOverrides.extensions must be a map when set" $key) -}}
        {{- end -}}
        {{- if hasKey $source.ceOverrides.extensions "type" -}}
          {{- fail (printf "pingsources.%s.ceOverrides.extensions.type cannot be overridden (PingSource fixes the event type at dev.knative.sources.ping)" $key) -}}
        {{- end -}}
      {{- end -}}
      {{- if or (gt (len $key) 63) (not (regexMatch "^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" $key)) -}}
        {{- fail (printf "pingsources.%s must be a DNS-1123 label" $key) -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}

  {{/* cert-manager issuer validation: an enabled certManager block must resolve to a non-empty issuer name (locally or via global.certManager.issuerRef.name) */}}
  {{- $globalIssuerName := "" }}
  {{- if and .Values.global .Values.global.certManager -}}
    {{- $globalIssuerName = .Values.global.certManager.issuerRef.name | default "" -}}
  {{- end -}}
  {{- if and .Values.postgres.enabled .Values.postgres.certManager .Values.postgres.certManager.enabled -}}
    {{- $issuerName := .Values.postgres.certManager.issuerRef.name | default $globalIssuerName | toString | trim -}}
    {{- if not $issuerName -}}
      {{- fail "postgres.certManager: issuerRef.name must be set (locally or via global.certManager.issuerRef.name) when certManager is enabled — an empty issuerRef produces an invalid Certificate" -}}
    {{- end -}}
  {{- end -}}
  {{- if and .Values.dragonfly.enabled .Values.dragonfly.tls .Values.dragonfly.tls.certManager .Values.dragonfly.tls.certManager.enabled -}}
    {{- $issuerName := .Values.dragonfly.tls.certManager.issuerRef.name | default $globalIssuerName | toString | trim -}}
    {{- if not $issuerName -}}
      {{- fail "dragonfly.tls.certManager: issuerRef.name must be set (locally or via global.certManager.issuerRef.name) when certManager is enabled — an empty issuerRef produces an invalid Certificate" -}}
    {{- end -}}
  {{- end -}}

  {{/* dragonfly replica and PDB validation */}}
  {{- if .Values.dragonfly.enabled -}}
    {{- include "ksvc.validate.requireInteger" (dict "value" .Values.dragonfly.replicas "path" "dragonfly.replicas") -}}
    {{- $dfReplicas := int .Values.dragonfly.replicas -}}
    {{- if or (lt $dfReplicas 1) (gt $dfReplicas 16) -}}
      {{- fail (printf "dragonfly.replicas must be >= 1 and <= 16 (got %d)" $dfReplicas) -}}
    {{- end -}}
    {{- include "ksvc.validate.requireInteger" (dict "value" .Values.dragonfly.pdb.minAvailable "path" "dragonfly.pdb.minAvailable") -}}
    {{- $dfPdbMinAvailable := int .Values.dragonfly.pdb.minAvailable -}}
    {{- include "ksvc.validate.requireInteger" (dict "value" .Values.dragonfly.pdb.maxUnavailable "path" "dragonfly.pdb.maxUnavailable") -}}
    {{- $dfPdbMaxUnavailable := int .Values.dragonfly.pdb.maxUnavailable -}}
    {{- if and (ne $dfPdbMinAvailable 0) (ne $dfPdbMaxUnavailable 0) -}}
      {{- fail "dragonfly.pdb: minAvailable and maxUnavailable are mutually exclusive — set one of them to 0" -}}
    {{- end -}}
    {{- if and (ne $dfPdbMinAvailable 0) (gt $dfPdbMinAvailable $dfReplicas) -}}
      {{- fail (printf "dragonfly.pdb.minAvailable (%d) must be <= dragonfly.replicas (%d)" $dfPdbMinAvailable $dfReplicas) -}}
    {{- end -}}
  {{- end -}}

  {{/* dragonfly snapshot bucketRef validation (defensive read) */}}
  {{- $dfBucketRef := .Values.dragonfly.snapshot.bucketRef | default "" -}}
  {{- if $dfBucketRef -}}
    {{- if or (not .Values.dragonfly.enabled) (not .Values.dragonfly.snapshot.enabled) -}}
      {{- fail "dragonfly.snapshot.bucketRef requires dragonfly.enabled and dragonfly.snapshot.enabled" -}}
    {{- end -}}
    {{- if not (hasKey .Values.objectBuckets $dfBucketRef) -}}
      {{- fail (printf "dragonfly.snapshot.bucketRef references '%s' which does not exist in objectBuckets" $dfBucketRef) -}}
    {{- end -}}
    {{- if .Values.dragonfly.snapshot.existingPersistentVolumeClaimName -}}
      {{- fail "dragonfly.snapshot: bucketRef and existingPersistentVolumeClaimName are mutually exclusive" -}}
    {{- end -}}
    {{- if not (index .Values.objectBuckets $dfBucketRef).endpointURL -}}
      {{- fail "dragonfly.snapshot.bucketRef requires an endpointURL on the referenced bucket" -}}
    {{- end -}}
  {{- end -}}

  {{/* lakehouse.gravitino validation (runs only when enabled) */}}
  {{- if and .Values.lakehouse (kindIs "map" .Values.lakehouse.gravitino) .Values.lakehouse.gravitino.enabled -}}
    {{- $g := .Values.lakehouse.gravitino -}}
    {{- if not (kindIs "map" $g.image) -}}
      {{- fail "lakehouse.gravitino.image must be a map" -}}
    {{- end -}}
    {{- if not $g.image.repository -}}
      {{- fail "lakehouse.gravitino.image.repository is required when lakehouse.gravitino.enabled=true" -}}
    {{- end -}}
    {{- if not $g.image.tag -}}
      {{- fail "lakehouse.gravitino.image.tag is required when lakehouse.gravitino.enabled=true" -}}
    {{- end -}}
    {{- if eq (lower (toString $g.image.tag)) "latest" -}}
      {{- fail "lakehouse.gravitino.image.tag must pin a concrete Gravitino release, not latest" -}}
    {{- end -}}
    {{- if not (has $g.image.pullPolicy (list "Always" "IfNotPresent" "Never")) -}}
      {{- fail (printf "lakehouse.gravitino.image.pullPolicy must be one of Always, IfNotPresent, Never (got %v)" $g.image.pullPolicy) -}}
    {{- end -}}
    {{- include "ksvc.validate.requireInteger" (dict "value" $g.replicas "path" "lakehouse.gravitino.replicas") -}}
    {{- $replicas := int $g.replicas -}}
    {{- if or (lt $replicas 1) (gt $replicas 16) -}}
      {{- fail (printf "lakehouse.gravitino.replicas must be >= 1 and <= 16 (got %d)" $replicas) -}}
    {{- end -}}
    {{- include "ksvc.validate.requireInteger" (dict "value" $g.port "path" "lakehouse.gravitino.port") -}}
    {{- $port := int $g.port -}}
    {{- if or (lt $port 1) (gt $port 65535) -}}
      {{- fail (printf "lakehouse.gravitino.port must be between 1 and 65535 (got %d)" $port) -}}
    {{- end -}}
    {{- include "ksvc.validate.requireInteger" (dict "value" $g.iceberg.port "path" "lakehouse.gravitino.iceberg.port") -}}
    {{- $icebergPort := int $g.iceberg.port -}}
    {{- if or (lt $icebergPort 1) (gt $icebergPort 65535) -}}
      {{- fail (printf "lakehouse.gravitino.iceberg.port must be between 1 and 65535 (got %d)" $icebergPort) -}}
    {{- end -}}
    {{- if not (kindIs "map" $g.resources) -}}
      {{- fail "lakehouse.gravitino.resources must be a map" -}}
    {{- end -}}
    {{- if and (hasKey $g.resources "requests") (not (kindIs "map" (index $g.resources "requests"))) -}}
      {{- fail "lakehouse.gravitino.resources.requests must be a map" -}}
    {{- end -}}
    {{- if and (hasKey $g.resources "limits") (not (kindIs "map" (index $g.resources "limits"))) -}}
      {{- fail "lakehouse.gravitino.resources.limits must be a map" -}}
    {{- end -}}
    {{- if not (kindIs "map" $g.service) -}}
      {{- fail "lakehouse.gravitino.service must be a map" -}}
    {{- end -}}
    {{- if not (has $g.service.type (list "ClusterIP" "NodePort" "LoadBalancer")) -}}
      {{- fail (printf "lakehouse.gravitino.service.type must be one of ClusterIP, NodePort, LoadBalancer (got %v)" $g.service.type) -}}
    {{- end -}}
    {{- include "ksvc.validate.requireInteger" (dict "value" $g.service.port "path" "lakehouse.gravitino.service.port") -}}
    {{- $servicePort := int $g.service.port -}}
    {{- if or (lt $servicePort 1) (gt $servicePort 65535) -}}
      {{- fail (printf "lakehouse.gravitino.service.port must be between 1 and 65535 (got %d)" $servicePort) -}}
    {{- end -}}
    {{- if and $g.service.annotations (not (kindIs "map" $g.service.annotations)) -}}
      {{- fail "lakehouse.gravitino.service.annotations must be a map" -}}
    {{- end -}}
    {{- if and $g.service.labels (not (kindIs "map" $g.service.labels)) -}}
      {{- fail "lakehouse.gravitino.service.labels must be a map" -}}
    {{- end -}}
    {{- if not (kindIs "map" $g.securityContext) -}}
      {{- fail "lakehouse.gravitino.securityContext must be a map" -}}
    {{- end -}}
    {{- if not (kindIs "map" $g.podSecurityContext) -}}
      {{- fail "lakehouse.gravitino.podSecurityContext must be a map" -}}
    {{- end -}}
    {{- if not (kindIs "map" $g.probes) -}}
      {{- fail "lakehouse.gravitino.probes must be a map" -}}
    {{- end -}}
    {{- range $probeName := list "liveness" "readiness" -}}
      {{- $probe := index $g.probes $probeName | default dict -}}
      {{- if not (kindIs "map" $probe) -}}
        {{- fail (printf "lakehouse.gravitino.probes.%s must be a map" $probeName) -}}
      {{- end -}}
      {{- if or (not $probe.path) (not (regexMatch "^/" (toString $probe.path))) -}}
        {{- fail (printf "lakehouse.gravitino.probes.%s.path must start with /" $probeName) -}}
      {{- end -}}
      {{- include "ksvc.validate.requireInteger" (dict "value" $probe.port "path" (printf "lakehouse.gravitino.probes.%s.port" $probeName)) -}}
      {{- $probePort := int $probe.port -}}
      {{- if or (lt $probePort 1) (gt $probePort 65535) -}}
        {{- fail (printf "lakehouse.gravitino.probes.%s.port must be between 1 and 65535 (got %d)" $probeName $probePort) -}}
      {{- end -}}
      {{- include "ksvc.validate.requireInteger" (dict "value" $probe.initialDelaySeconds "path" (printf "lakehouse.gravitino.probes.%s.initialDelaySeconds" $probeName)) -}}
      {{- if lt (int $probe.initialDelaySeconds) 0 -}}
        {{- fail (printf "lakehouse.gravitino.probes.%s.initialDelaySeconds must be >= 0 (got %d)" $probeName (int $probe.initialDelaySeconds)) -}}
      {{- end -}}
      {{- include "ksvc.validate.requireInteger" (dict "value" $probe.periodSeconds "path" (printf "lakehouse.gravitino.probes.%s.periodSeconds" $probeName)) -}}
      {{- if lt (int $probe.periodSeconds) 1 -}}
        {{- fail (printf "lakehouse.gravitino.probes.%s.periodSeconds must be >= 1 (got %d)" $probeName (int $probe.periodSeconds)) -}}
      {{- end -}}
      {{- include "ksvc.validate.requireInteger" (dict "value" $probe.timeoutSeconds "path" (printf "lakehouse.gravitino.probes.%s.timeoutSeconds" $probeName)) -}}
      {{- if lt (int $probe.timeoutSeconds) 1 -}}
        {{- fail (printf "lakehouse.gravitino.probes.%s.timeoutSeconds must be >= 1 (got %d)" $probeName (int $probe.timeoutSeconds)) -}}
      {{- end -}}
      {{- include "ksvc.validate.requireInteger" (dict "value" $probe.failureThreshold "path" (printf "lakehouse.gravitino.probes.%s.failureThreshold" $probeName)) -}}
      {{- if lt (int $probe.failureThreshold) 1 -}}
        {{- fail (printf "lakehouse.gravitino.probes.%s.failureThreshold must be >= 1 (got %d)" $probeName (int $probe.failureThreshold)) -}}
      {{- end -}}
    {{- end -}}
    {{- if not (kindIs "map" $g.metastore) -}}
      {{- fail "lakehouse.gravitino.metastore must be a map" -}}
    {{- end -}}
    {{- if not (trim (toString $g.metastore.jdbcUrl)) -}}
      {{- fail "lakehouse.gravitino.metastore.jdbcUrl is required when lakehouse.gravitino.enabled=true" -}}
    {{- end -}}
    {{- if not (or (hasPrefix "jdbc:postgresql:" (toString $g.metastore.jdbcUrl)) (hasPrefix "jdbc:mysql:" (toString $g.metastore.jdbcUrl))) -}}
      {{- fail (printf "lakehouse.gravitino.metastore.jdbcUrl must be a PostgreSQL or MySQL JDBC URL (got %v)" $g.metastore.jdbcUrl) -}}
    {{- end -}}
    {{- include "ksvc.validate.gravitinoSecretRef" (dict "ref" $g.metastore.userSecretRef "path" "lakehouse.gravitino.metastore.userSecretRef") -}}
    {{- include "ksvc.validate.gravitinoSecretRef" (dict "ref" $g.metastore.passwordSecretRef "path" "lakehouse.gravitino.metastore.passwordSecretRef") -}}
    {{- if not (kindIs "map" $g.iceberg) -}}
      {{- fail "lakehouse.gravitino.iceberg must be a map" -}}
    {{- end -}}
    {{- if not (trim (toString $g.iceberg.catalogName)) -}}
      {{- fail "lakehouse.gravitino.iceberg.catalogName is required when lakehouse.gravitino.enabled=true" -}}
    {{- end -}}
    {{- if not (kindIs "map" $g.iceberg.jdbc) -}}
      {{- fail "lakehouse.gravitino.iceberg.jdbc must be a map" -}}
    {{- end -}}
    {{- if not (trim (toString $g.iceberg.jdbc.url)) -}}
      {{- fail "lakehouse.gravitino.iceberg.jdbc.url is required when lakehouse.gravitino.enabled=true" -}}
    {{- end -}}
    {{- if not (or (hasPrefix "jdbc:postgresql:" (toString $g.iceberg.jdbc.url)) (hasPrefix "jdbc:mysql:" (toString $g.iceberg.jdbc.url))) -}}
      {{- fail (printf "lakehouse.gravitino.iceberg.jdbc.url must be a PostgreSQL or MySQL JDBC URL (got %v)" $g.iceberg.jdbc.url) -}}
    {{- end -}}
    {{- include "ksvc.validate.gravitinoSecretRef" (dict "ref" $g.iceberg.jdbc.userSecretRef "path" "lakehouse.gravitino.iceberg.jdbc.userSecretRef") -}}
    {{- include "ksvc.validate.gravitinoSecretRef" (dict "ref" $g.iceberg.jdbc.passwordSecretRef "path" "lakehouse.gravitino.iceberg.jdbc.passwordSecretRef") -}}
    {{- if not (kindIs "map" $g.iceberg.warehouse) -}}
      {{- fail "lakehouse.gravitino.iceberg.warehouse must be a map" -}}
    {{- end -}}
    {{- $bucketRef := $g.iceberg.warehouse.bucketRef | default "" | toString -}}
    {{- if not $bucketRef -}}
      {{- fail "lakehouse.gravitino.iceberg.warehouse.bucketRef is required when lakehouse.gravitino.enabled=true" -}}
    {{- end -}}
    {{- if not (hasKey (.Values.objectBuckets | default dict) $bucketRef) -}}
      {{- fail (printf "lakehouse.gravitino.iceberg.warehouse.bucketRef references '%s' which does not exist in objectBuckets" $bucketRef) -}}
    {{- end -}}
    {{- $auth := $g.iceberg.auth | default dict -}}
    {{- $authSecret := $auth.existingSecret | default dict -}}
    {{- if or $auth.enabled $authSecret.name $authSecret.key -}}
      {{- fail "lakehouse.gravitino.iceberg.auth is not supported with the pinned Gravitino 2.0.0 chart wiring — the Iceberg REST endpoint inherits the Gravitino server authenticators and has no Secret-backed client auth configuration; remove iceberg.auth or leave it disabled" -}}
    {{- end -}}
    {{- $pdb := $g.podDisruptionBudget | default dict -}}
    {{- if not (kindIs "map" $pdb) -}}
      {{- fail "lakehouse.gravitino.podDisruptionBudget must be a map" -}}
    {{- end -}}
    {{- $minRaw := index $pdb "minAvailable" -}}
    {{- $maxRaw := index $pdb "maxUnavailable" -}}
    {{- $minSet := false -}}
    {{- $maxSet := false -}}
    {{- $minInt := 0 -}}
    {{- if kindIs "string" $minRaw -}}
      {{- if trim $minRaw -}}
        {{- if not (regexMatch "^[0-9]+%$" (trim $minRaw)) -}}
          {{- fail (printf "lakehouse.gravitino.podDisruptionBudget.minAvailable must be a non-negative integer or percentage string (got %v)" $minRaw) -}}
        {{- end -}}
        {{- $minSet = true -}}
      {{- end -}}
    {{- else -}}
      {{- include "ksvc.validate.requireInteger" (dict "value" $minRaw "path" "lakehouse.gravitino.podDisruptionBudget.minAvailable") -}}
      {{- $minInt = int $minRaw -}}
      {{- if lt $minInt 0 -}}
        {{- fail (printf "lakehouse.gravitino.podDisruptionBudget.minAvailable must be >= 0 (got %d)" $minInt) -}}
      {{- end -}}
      {{- if gt $minInt 0 -}}{{- $minSet = true -}}{{- end -}}
    {{- end -}}
    {{- if kindIs "string" $maxRaw -}}
      {{- if trim $maxRaw -}}
        {{- if not (regexMatch "^[0-9]+%$" (trim $maxRaw)) -}}
          {{- fail (printf "lakehouse.gravitino.podDisruptionBudget.maxUnavailable must be a non-negative integer or percentage string (got %v)" $maxRaw) -}}
        {{- end -}}
        {{- $maxSet = true -}}
      {{- end -}}
    {{- else -}}
      {{- include "ksvc.validate.requireInteger" (dict "value" $maxRaw "path" "lakehouse.gravitino.podDisruptionBudget.maxUnavailable") -}}
      {{- $maxInt := int $maxRaw -}}
      {{- if lt $maxInt 0 -}}
        {{- fail (printf "lakehouse.gravitino.podDisruptionBudget.maxUnavailable must be >= 0 (got %d)" $maxInt) -}}
      {{- end -}}
      {{- if gt $maxInt 0 -}}{{- $maxSet = true -}}{{- end -}}
    {{- end -}}
    {{- if and $minSet $maxSet -}}
      {{- fail "lakehouse.gravitino.podDisruptionBudget: minAvailable and maxUnavailable are mutually exclusive — set one of them to 0" -}}
    {{- end -}}
    {{- if and $g.podDisruptionBudget.enabled (not $minSet) (not $maxSet) -}}
      {{- fail "lakehouse.gravitino.podDisruptionBudget: exactly one of minAvailable or maxUnavailable must be set when enabled" -}}
    {{- end -}}
    {{- if and $minSet (kindIs "string" $minRaw) -}}
    {{- else if and $minSet (gt $minInt $replicas) -}}
      {{- fail (printf "lakehouse.gravitino.podDisruptionBudget.minAvailable (%d) must be <= lakehouse.gravitino.replicas (%d)" $minInt $replicas) -}}
    {{- end -}}
  {{- end -}}
{{- end }}

{{/*
ksvc.validate.gravitinoSecretRef — Validate a { name, key } Secret reference used
by the Gravitino component. Both fields are required when enabled.
*/}}
{{- define "ksvc.validate.gravitinoSecretRef" -}}
{{- $ref := .ref | default dict -}}
{{- if not (kindIs "map" $ref) -}}
  {{- fail (printf "%s must be a map" .path) -}}
{{- end -}}
{{- $name := $ref.name | default "" | toString -}}
{{- $key := $ref.key | default "" | toString -}}
{{- if not $name -}}
  {{- fail (printf "%s.name is required when lakehouse.gravitino.enabled=true" .path) -}}
{{- end -}}
{{- if gt (len $name) 253 -}}
  {{- fail (printf "%s.name must be <= 253 characters (got %d)" .path (len $name)) -}}
{{- end -}}
{{- if not (regexMatch "^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$" $name) -}}
  {{- fail (printf "%s.name must be a valid Kubernetes Secret name (got %v)" .path $name) -}}
{{- end -}}
{{- if not $key -}}
  {{- fail (printf "%s.key is required when lakehouse.gravitino.enabled=true" .path) -}}
{{- end -}}
{{- if gt (len $key) 253 -}}
  {{- fail (printf "%s.key must be <= 253 characters (got %d)" .path (len $key)) -}}
{{- end -}}
{{- if not (regexMatch "^[-._a-zA-Z0-9]+$" $key) -}}
  {{- fail (printf "%s.key must be a valid Secret key (got %v)" .path $key) -}}
{{- end -}}
{{- end }}

{{/*
ksvc.validate.dns1123Subdomain — Return "true" when the value is a DNS-1123
subdomain: dot-separated labels, each 1-63 lowercase alphanumeric characters
with hyphens allowed only internally, and a total length of at most 253.
Returns empty otherwise.
*/}}
{{- define "ksvc.validate.dns1123Subdomain" -}}
{{- $value := . -}}
{{- $valid := and (kindIs "string" $value) (gt (len $value) 0) (le (len $value) 253) -}}
{{- if $valid -}}
  {{- range $label := splitList "." $value -}}
    {{- if not (and (gt (len $label) 0) (le (len $label) 63) (regexMatch "^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" $label)) -}}
      {{- $valid = false -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- if $valid -}}true{{- end -}}
{{- end }}

{{/*
ksvc.validate.kafkaTopicName — Return "true" when the value is a valid Kafka
topic name: 1-249 ASCII letters/digits plus '.', '_', and '-', and not the
reserved names '.' or '..'. Returns empty otherwise.
*/}}
{{- define "ksvc.validate.kafkaTopicName" -}}
{{- $value := . -}}
{{- if and (kindIs "string" $value) (gt (len $value) 0) (le (len $value) 249) (ne $value ".") (ne $value "..") (regexMatch "^[A-Za-z0-9._-]+$" $value) -}}true{{- end -}}
{{- end }}

{{/*
ksvc.validate.secretName — Validate a referenced Kubernetes Secret name
(DNS-1123 subdomain, each dot-separated label 1-63 characters, max 253 total).
*/}}
{{- define "ksvc.validate.secretName" -}}
{{- $v := .value | default "" | toString -}}
{{- if or (not $v) (gt (len $v) 253) (not (regexMatch "^[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?)*$" $v)) -}}
  {{- fail (printf "%s must be a valid Kubernetes Secret name (DNS-1123 subdomain, each label 1-63 characters, max 253 characters) (got %v)" .path .value) -}}
{{- end -}}
{{- end }}

{{/*
ksvc.validate.configMapName — Validate a referenced Kubernetes ConfigMap name
(DNS-1123 subdomain, each dot-separated label 1-63 characters, max 253 total).
*/}}
{{- define "ksvc.validate.configMapName" -}}
{{- $v := .value | default "" | toString -}}
{{- if or (not $v) (gt (len $v) 253) (not (regexMatch "^[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?)*$" $v)) -}}
  {{- fail (printf "%s must be a valid Kubernetes ConfigMap name (DNS-1123 subdomain, each label 1-63 characters, max 253 characters) (got %v)" .path .value) -}}
{{- end -}}
{{- end }}

{{/*
ksvc.validate.secretKey — Validate a referenced Kubernetes Secret data key.
*/}}
{{- define "ksvc.validate.secretKey" -}}
{{- $v := .value | default "" | toString -}}
{{- if or (not $v) (gt (len $v) 253) (not (regexMatch "^[-._a-zA-Z0-9]+$" $v)) -}}
  {{- fail (printf "%s must be a valid Kubernetes Secret key (alphanumeric, '-', '_', or '.', max 253 characters) (got %v)" .path .value) -}}
{{- end -}}
{{- end }}

{{/*
ksvc.validate.rejectUnknownKeys — Fail when a map contains a key outside the
allowed list. Used to enforce strict value shapes for wrapper charts that
bypass values.schema.json.
*/}}
{{- define "ksvc.validate.rejectUnknownKeys" -}}
{{- $allowed := .allowed -}}
{{- range $key, $_ := .map -}}
  {{- if not (has $key $allowed) -}}
    {{- $message := printf "%s.%s is not a supported field (allowed: %s)" $.path $key (join ", " $allowed) -}}
    {{- if $.hint -}}
      {{- $message = printf "%s — %s" $message $.hint -}}
    {{- end -}}
    {{- fail $message -}}
  {{- end -}}
{{- end -}}
{{- end }}

{{/*
ksvc.validate.kafkaSchemaRegistryShapes — Validate kafka.schemaRegistry nesting
shapes and reject unknown keys before defaults are merged. Consumer wrapper
charts can bypass the library chart's values.schema.json, so non-map values
would otherwise produce cryptic template errors or be silently replaced by
defaults, and unknown keys (including inline credentials) would be ignored.
*/}}
{{- define "ksvc.validate.kafkaSchemaRegistryShapes" -}}
{{- $kafka := .Values.kafka -}}
{{- if and $kafka (not (kindIs "map" $kafka)) -}}
  {{- fail (printf "kafka must be a map (got %v)" $kafka) -}}
{{- end -}}
{{- if and (kindIs "map" $kafka) (hasKey $kafka "schemaRegistry") -}}
  {{- $sr := $kafka.schemaRegistry -}}
  {{- if not (kindIs "map" $sr) -}}
    {{- fail (printf "kafka.schemaRegistry must be a map (got %v)" $sr) -}}
  {{- end -}}
  {{- include "ksvc.validate.rejectUnknownKeys" (dict "map" $sr "path" "kafka.schemaRegistry" "allowed" (list "enabled" "endpoint" "compatibility" "auth" "tls")) -}}
  {{- if hasKey $sr "auth" -}}
    {{- $auth := $sr.auth -}}
    {{- if not (kindIs "map" $auth) -}}
      {{- fail (printf "kafka.schemaRegistry.auth must be a map (got %v)" $auth) -}}
    {{- end -}}
    {{- include "ksvc.validate.rejectUnknownKeys" (dict "map" $auth "path" "kafka.schemaRegistry.auth" "allowed" (list "enabled" "existingSecret" "tokenKey") "hint" "inline credentials are not supported; reference an existing Secret via auth.existingSecret.name") -}}
    {{- if hasKey $auth "existingSecret" -}}
      {{- $existingSecret := $auth.existingSecret -}}
      {{- if not (kindIs "map" $existingSecret) -}}
        {{- fail (printf "kafka.schemaRegistry.auth.existingSecret must be a map (got %v)" $existingSecret) -}}
      {{- end -}}
      {{- include "ksvc.validate.rejectUnknownKeys" (dict "map" $existingSecret "path" "kafka.schemaRegistry.auth.existingSecret" "allowed" (list "name")) -}}
    {{- end -}}
  {{- end -}}
  {{- if hasKey $sr "tls" -}}
    {{- $tls := $sr.tls -}}
    {{- if not (kindIs "map" $tls) -}}
      {{- fail (printf "kafka.schemaRegistry.tls must be a map (got %v)" $tls) -}}
    {{- end -}}
    {{- include "ksvc.validate.rejectUnknownKeys" (dict "map" $tls "path" "kafka.schemaRegistry.tls" "allowed" (list "enabled" "caCertSecret" "caCertKey" "certSecret" "certKey" "keySecret" "keyKey")) -}}
  {{- end -}}
{{- end -}}
{{- end }}

{{/*
ksvc.validate.requireInteger — Reject non-integer numeric values before they are
truncated by `int` (which would turn 1.5 into 1 and let invalid values through).
Accepts integer kinds and whole floats (e.g. 10.0); rejects fractional floats,
non-numeric strings, and non-numeric kinds. Negative integers are allowed here so
that the existing range checks (>= 0 / >= 1) keep producing their original messages.
*/}}
{{- define "ksvc.validate.requireInteger" -}}
{{- $v := .value -}}
{{- if kindIs "string" $v -}}
  {{- if not (regexMatch "^-?[0-9]+$" $v) -}}
    {{- fail (printf "%s must be an integer (got %s)" .path $v) -}}
  {{- end -}}
{{- else if kindIs "float64" $v -}}
  {{- if ne $v (floor $v) -}}
    {{- fail (printf "%s must be an integer (got %v)" .path $v) -}}
  {{- end -}}
{{- else if or (kindIs "bool" $v) (kindIs "slice" $v) (kindIs "map" $v) (kindIs "invalid" $v) -}}
  {{- fail (printf "%s must be an integer (got %v)" .path $v) -}}
{{- end -}}
{{- end }}


{{/*
ksvc.validate.serviceKafkaShapes — Validate services.<key>.kafka nesting shapes
before defaults are merged. Consumer wrapper charts can bypass
values.schema.json, so non-map values would otherwise fail with cryptic merge
errors or be silently ignored.
*/}}
{{- define "ksvc.validate.serviceKafkaShapes" -}}
{{- $services := .Values.services -}}
{{- if kindIs "map" $services -}}
  {{- range $svcKey, $svc := $services -}}
    {{- if and (kindIs "map" $svc) (hasKey $svc "kafka") -}}
      {{- $binding := index $svc "kafka" -}}
      {{- if not (kindIs "map" $binding) -}}
        {{- fail (printf "services.%s.kafka must be a map (got %v)" $svcKey $binding) -}}
      {{- end -}}
      {{- include "ksvc.validate.rejectUnknownKeys" (dict "map" $binding "path" (printf "services.%s.kafka" $svcKey) "allowed" (list "mode" "configMapName" "envNames" "bootstrapServers" "securityProtocol" "tls" "sasl")) -}}
      {{- if hasKey $binding "envNames" -}}
        {{- $envNames := index $binding "envNames" -}}
        {{- if not (kindIs "map" $envNames) -}}
          {{- fail (printf "services.%s.kafka.envNames must be a map (got %v)" $svcKey $envNames) -}}
        {{- end -}}
        {{- $allowedEnv := list "bootstrapServers" "securityProtocol" "saslMechanism" "saslUsername" "saslPassword" "sslCaCert" "sslCert" "sslKey" "topics" "sources" -}}
        {{- range $envKey, $_ := $envNames -}}
          {{- if not (has $envKey $allowedEnv) -}}
            {{- fail (printf "services.%s.kafka.envNames.%s is not a supported field (allowed: %s)" $svcKey $envKey (join ", " $allowedEnv)) -}}
          {{- end -}}
        {{- end -}}
        {{- if hasKey $envNames "topics" -}}
          {{- if not (kindIs "map" (index $envNames "topics")) -}}
            {{- fail (printf "services.%s.kafka.envNames.topics must be a map (got %v)" $svcKey (index $envNames "topics")) -}}
          {{- end -}}
        {{- end -}}
        {{- if hasKey $envNames "sources" -}}
          {{- if not (kindIs "map" (index $envNames "sources")) -}}
            {{- fail (printf "services.%s.kafka.envNames.sources must be a map (got %v)" $svcKey (index $envNames "sources")) -}}
          {{- end -}}
        {{- end -}}
      {{- end -}}
      {{- if hasKey $binding "tls" -}}
        {{- if not (kindIs "map" (index $binding "tls")) -}}
          {{- fail (printf "services.%s.kafka.tls must be a map (got %v)" $svcKey (index $binding "tls")) -}}
        {{- end -}}
      {{- end -}}
      {{- if hasKey $binding "sasl" -}}
        {{- if not (kindIs "map" (index $binding "sasl")) -}}
          {{- fail (printf "services.%s.kafka.sasl must be a map (got %v)" $svcKey (index $binding "sasl")) -}}
        {{- end -}}
      {{- end -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- end }}

{{/*
ksvc.validate.kafkaBindings — Validate opt-in services.<key>.kafka bindings
after defaults are applied. Checks shapes, contradiction between explicit
overrides and chart-managed cluster settings, external TLS/SASL references,
envNames targets, topic/source references, and conflict-free rendering.
*/}}
{{- define "ksvc.validate.kafkaBindings" -}}
{{- $services := .Values.services | default dict -}}
{{- if not (kindIs "map" $services) -}}{{- $services = dict -}}{{- end -}}
{{- $kafka := .Values.kafka | default dict -}}
{{- $cluster := $kafka.cluster | default dict -}}
{{- $managed := eq (toString (dig "enabled" false $cluster)) "true" -}}
{{- $clusterTLS := and $managed (eq (toString (dig "tls" "enabled" false $cluster)) "true") -}}
{{- $clusterSASL := and $managed (eq (toString (dig "auth" "type" "none" $cluster)) "scram") -}}
{{- range $svcKey := keys $services | sortAlpha -}}
  {{- $svc := index $services $svcKey -}}
  {{- if and (kindIs "map" $svc) (hasKey $svc "kafka") -}}
    {{- $binding := index $svc "kafka" -}}
    {{- $bindingPath := printf "services.%s.kafka" $svcKey -}}
    {{- if not (kindIs "map" $binding) -}}
      {{- fail (printf "%s must be a map (got %v)" $bindingPath $binding) -}}
    {{- end -}}
    {{- include "ksvc.validate.rejectUnknownKeys" (dict "map" $binding "path" $bindingPath "allowed" (list "mode" "configMapName" "envNames" "bootstrapServers" "securityProtocol" "tls" "sasl")) -}}

    {{- $mode := "env" -}}
    {{- if and (hasKey $binding "mode") (not (kindIs "invalid" (index $binding "mode"))) -}}
      {{- if not (kindIs "string" (index $binding "mode")) -}}
        {{- fail (printf "%s.mode must be one of env, envFrom (got %v)" $bindingPath (index $binding "mode")) -}}
      {{- end -}}
      {{- $mode = trim (index $binding "mode") -}}
    {{- end -}}
    {{- if not (has $mode (list "env" "envFrom")) -}}
      {{- fail (printf "%s.mode must be one of env, envFrom (got %v)" $bindingPath (index $binding "mode")) -}}
    {{- end -}}

    {{- $configMapName := "" -}}
    {{- if and (hasKey $binding "configMapName") (not (kindIs "invalid" (index $binding "configMapName"))) -}}
      {{- $cmRaw := index $binding "configMapName" -}}
      {{- if not (kindIs "string" $cmRaw) -}}
        {{- fail (printf "%s.configMapName must be a valid Kubernetes ConfigMap name (got %v)" $bindingPath $cmRaw) -}}
      {{- end -}}
      {{- $configMapName = trim $cmRaw -}}
      {{- if $configMapName -}}
        {{- include "ksvc.validate.configMapName" (dict "value" $configMapName "path" (printf "%s.configMapName" $bindingPath)) -}}
      {{- end -}}
    {{- end -}}

    {{- /* bootstrapServers explicit override */ -}}
    {{- $explicitServers := list -}}
    {{- $bootstrapSet := false -}}
    {{- if and (hasKey $binding "bootstrapServers") (not (kindIs "invalid" (index $binding "bootstrapServers"))) -}}
      {{- $bootstrapSet = true -}}
      {{- $serversRaw := index $binding "bootstrapServers" -}}
      {{- if kindIs "string" $serversRaw -}}
        {{- range $part := splitList "," $serversRaw -}}
          {{- $trimmed := trim $part -}}
          {{- if $trimmed -}}{{- $explicitServers = append $explicitServers $trimmed -}}{{- end -}}
        {{- end -}}
      {{- else if kindIs "slice" $serversRaw -}}
        {{- range $part := $serversRaw -}}
          {{- if not (kindIs "string" $part) -}}
            {{- fail (printf "%s.bootstrapServers must be a non-empty list of strings or a comma-separated string" $bindingPath) -}}
          {{- end -}}
          {{- $trimmed := trim $part -}}
          {{- if not $trimmed -}}
            {{- fail (printf "%s.bootstrapServers entries must not be empty" $bindingPath) -}}
          {{- end -}}
          {{- $explicitServers = append $explicitServers $trimmed -}}
        {{- end -}}
      {{- else -}}
        {{- fail (printf "%s.bootstrapServers must be a non-empty list of strings or a comma-separated string (got %v)" $bindingPath $serversRaw) -}}
      {{- end -}}
      {{- if eq (len $explicitServers) 0 -}}
        {{- fail (printf "%s.bootstrapServers must contain at least one server" $bindingPath) -}}
      {{- end -}}
      {{- if and $managed (ne (toJson $explicitServers) (toJson (list (include "ksvc.kafkaBootstrapServers" $)))) -}}
        {{- fail (printf "%s.bootstrapServers must not contradict kafka.cluster.enabled=true (derived: %s)" $bindingPath (include "ksvc.kafkaBootstrapServers" $)) -}}
      {{- end -}}
    {{- end -}}
    {{- if and $configMapName $bootstrapSet -}}
      {{- fail (printf "%s cannot combine configMapName with bootstrapServers; the referenced ConfigMap supplies connection metadata" $bindingPath) -}}
    {{- end -}}

    {{- /* securityProtocol explicit override */ -}}
    {{- $protocolSet := false -}}
    {{- $protocolValue := "" -}}
    {{- if and (hasKey $binding "securityProtocol") (not (kindIs "invalid" (index $binding "securityProtocol"))) -}}
      {{- $protocolRaw := index $binding "securityProtocol" -}}
      {{- if not (kindIs "string" $protocolRaw) -}}
        {{- fail (printf "%s.securityProtocol must be one of PLAINTEXT, SSL, SASL_PLAINTEXT, SASL_SSL (got %v)" $bindingPath $protocolRaw) -}}
      {{- end -}}
      {{- $protocolValue = upper (trim $protocolRaw) -}}
      {{- if not (has $protocolValue (list "PLAINTEXT" "SSL" "SASL_PLAINTEXT" "SASL_SSL")) -}}
        {{- fail (printf "%s.securityProtocol must be one of PLAINTEXT, SSL, SASL_PLAINTEXT, SASL_SSL (got %v)" $bindingPath $protocolRaw) -}}
      {{- end -}}
      {{- $protocolSet = true -}}
      {{- if $configMapName -}}
        {{- fail (printf "%s cannot combine configMapName with securityProtocol; the referenced ConfigMap supplies connection metadata" $bindingPath) -}}
      {{- end -}}
    {{- end -}}

    {{- /* tls block validation */ -}}
    {{- $rawTls := index $binding "tls" | default dict -}}
    {{- if not (kindIs "map" $rawTls) -}}{{- $rawTls = dict -}}{{- end -}}
    {{- if gt (len $rawTls) 0 -}}
      {{- include "ksvc.validate.rejectUnknownKeys" (dict "map" $rawTls "path" (printf "%s.tls" $bindingPath) "allowed" (list "enabled" "caCertSecret" "caCertKey" "certSecret" "certKey" "keySecret" "keyKey")) -}}
    {{- end -}}
    {{- if and (hasKey $rawTls "enabled") (not (kindIs "invalid" (index $rawTls "enabled"))) -}}
      {{- if not (kindIs "bool" (index $rawTls "enabled")) -}}
        {{- fail (printf "%s.tls.enabled must be a boolean (got %v)" $bindingPath (index $rawTls "enabled")) -}}
      {{- end -}}
    {{- end -}}
    {{- range $field := list "caCertSecret" "caCertKey" "certSecret" "certKey" "keySecret" "keyKey" -}}
      {{- if and (hasKey $rawTls $field) (not (kindIs "invalid" (index $rawTls $field))) -}}
        {{- if not (kindIs "string" (index $rawTls $field)) -}}
          {{- fail (printf "%s.tls.%s must be a string (got %v)" $bindingPath $field (index $rawTls $field)) -}}
        {{- end -}}
      {{- end -}}
    {{- end -}}

    {{- /* sasl block validation */ -}}
    {{- $rawSasl := index $binding "sasl" | default dict -}}
    {{- if not (kindIs "map" $rawSasl) -}}{{- $rawSasl = dict -}}{{- end -}}
    {{- if gt (len $rawSasl) 0 -}}
      {{- include "ksvc.validate.rejectUnknownKeys" (dict "map" $rawSasl "path" (printf "%s.sasl" $bindingPath) "allowed" (list "enabled" "mechanism" "userSecret" "userKey" "passwordSecret" "passwordKey")) -}}
    {{- end -}}
    {{- if and (hasKey $rawSasl "enabled") (not (kindIs "invalid" (index $rawSasl "enabled"))) -}}
      {{- if not (kindIs "bool" (index $rawSasl "enabled")) -}}
        {{- fail (printf "%s.sasl.enabled must be a boolean (got %v)" $bindingPath (index $rawSasl "enabled")) -}}
      {{- end -}}
    {{- end -}}
    {{- range $field := list "mechanism" "userSecret" "userKey" "passwordSecret" "passwordKey" -}}
      {{- if and (hasKey $rawSasl $field) (not (kindIs "invalid" (index $rawSasl $field))) -}}
        {{- if not (kindIs "string" (index $rawSasl $field)) -}}
          {{- fail (printf "%s.sasl.%s must be a string (got %v)" $bindingPath $field (index $rawSasl $field)) -}}
        {{- end -}}
      {{- end -}}
    {{- end -}}

    {{- $resolved := include "ksvc.kafkaBindingResolve" (dict "root" $ "svcKey" $svcKey "binding" $binding) | fromJson -}}

    {{- /* managed cluster contradictions */ -}}
    {{- if $managed -}}
      {{- if and (hasKey $rawTls "enabled") (not (kindIs "invalid" (index $rawTls "enabled"))) -}}
        {{- $wantTLS := eq (toString (index $rawTls "enabled")) "true" -}}
        {{- if ne $wantTLS $clusterTLS -}}
          {{- fail (printf "%s.tls.enabled=%v contradicts kafka.cluster.tls.enabled=%v — a service binding cannot change the managed cluster's TLS listener" $bindingPath $wantTLS $clusterTLS) -}}
        {{- end -}}
      {{- end -}}
      {{- if and (hasKey $rawSasl "enabled") (not (kindIs "invalid" (index $rawSasl "enabled"))) -}}
        {{- $wantSASL := eq (toString (index $rawSasl "enabled")) "true" -}}
        {{- if ne $wantSASL $clusterSASL -}}
          {{- fail (printf "%s.sasl.enabled=%v contradicts kafka.cluster.auth.type=%s — set kafka.cluster.auth.type or remove the override" $bindingPath $wantSASL (dig "auth" "type" "none" $cluster)) -}}
        {{- end -}}
      {{- end -}}
      {{- $caRaw := index $rawTls "caCertSecret" | default "" | toString -}}
      {{- if and $caRaw (ne $caRaw $resolved.tlsCaCertSecret) -}}
        {{- fail (printf "%s.tls.caCertSecret=%s contradicts the chart-managed Kafka CA Secret %s" $bindingPath $caRaw $resolved.tlsCaCertSecret) -}}
      {{- end -}}
      {{- $caKeyRaw := index $rawTls "caCertKey" | default "" | toString -}}
      {{- if and $caKeyRaw (ne $caKeyRaw "ca.crt") -}}
        {{- fail (printf "%s.tls.caCertKey=%s contradicts the chart-managed Kafka CA key ca.crt" $bindingPath $caKeyRaw) -}}
      {{- end -}}
      {{- $certRaw := index $rawTls "certSecret" | default "" | toString -}}
      {{- if and $certRaw (ne $certRaw $resolved.tlsCertSecret) -}}
        {{- if not $resolved.tlsCertSecret -}}
          {{- fail (printf "%s.tls.certSecret is set but the managed Kafka cluster is not configured for client certificates (set kafka.cluster.tls.certManager.enabled=true and clientAuth=true)" $bindingPath) -}}
        {{- else -}}
          {{- fail (printf "%s.tls.certSecret=%s contradicts the chart-managed Kafka client certificate Secret %s" $bindingPath $certRaw $resolved.tlsCertSecret) -}}
        {{- end -}}
      {{- end -}}
      {{- $keyRaw := index $rawTls "keySecret" | default "" | toString -}}
      {{- if and $keyRaw (ne $keyRaw $resolved.tlsKeySecret) -}}
        {{- if not $resolved.tlsKeySecret -}}
          {{- fail (printf "%s.tls.keySecret is set but the managed Kafka cluster is not configured for client certificates (set kafka.cluster.tls.certManager.enabled=true and clientAuth=true)" $bindingPath) -}}
        {{- else -}}
          {{- fail (printf "%s.tls.keySecret=%s contradicts the chart-managed Kafka client key Secret %s" $bindingPath $keyRaw $resolved.tlsKeySecret) -}}
        {{- end -}}
      {{- end -}}
      {{- $certKeyRaw := index $rawTls "certKey" | default "" | toString -}}
      {{- if and $certKeyRaw (ne $certKeyRaw "tls.crt") -}}
        {{- fail (printf "%s.tls.certKey=%s contradicts the chart-managed Kafka client certificate key tls.crt" $bindingPath $certKeyRaw) -}}
      {{- end -}}
      {{- $keyKeyRaw := index $rawTls "keyKey" | default "" | toString -}}
      {{- if and $keyKeyRaw (ne $keyKeyRaw "tls.key") -}}
        {{- fail (printf "%s.tls.keyKey=%s contradicts the chart-managed Kafka client key key tls.key" $bindingPath $keyKeyRaw) -}}
      {{- end -}}
      {{- $mechanismRaw := index $rawSasl "mechanism" | default "" | toString -}}
      {{- if and $mechanismRaw (ne $mechanismRaw "SCRAM-SHA-512") -}}
        {{- fail (printf "%s.sasl.mechanism=%s contradicts the chart-managed SCRAM-SHA-512 user" $bindingPath $mechanismRaw) -}}
      {{- end -}}
      {{- $userSecretRaw := index $rawSasl "userSecret" | default "" | toString -}}
      {{- if and $userSecretRaw (ne $userSecretRaw $resolved.saslUserSecret) -}}
        {{- fail (printf "%s.sasl.userSecret=%s contradicts the chart-managed Kafka username Secret %s" $bindingPath $userSecretRaw $resolved.saslUserSecret) -}}
      {{- end -}}
      {{- $userKeyRaw := index $rawSasl "userKey" | default "" | toString -}}
      {{- if and $userKeyRaw (ne $userKeyRaw "user") -}}
        {{- fail (printf "%s.sasl.userKey=%s contradicts the chart-managed Kafka username key user" $bindingPath $userKeyRaw) -}}
      {{- end -}}
      {{- $passwordSecretRaw := index $rawSasl "passwordSecret" | default "" | toString -}}
      {{- if and $passwordSecretRaw (ne $passwordSecretRaw $resolved.saslPasswordSecret) -}}
        {{- fail (printf "%s.sasl.passwordSecret=%s contradicts the chart-managed Kafka password Secret %s" $bindingPath $passwordSecretRaw $resolved.saslPasswordSecret) -}}
      {{- end -}}
      {{- $passwordKeyRaw := index $rawSasl "passwordKey" | default "" | toString -}}
      {{- if and $passwordKeyRaw (ne $passwordKeyRaw "password") -}}
        {{- fail (printf "%s.sasl.passwordKey=%s contradicts the chart-managed Kafka password key password" $bindingPath $passwordKeyRaw) -}}
      {{- end -}}
    {{- end -}}

    {{- /* TLS fields require TLS and validate external references */ -}}
    {{- $tlsFieldSet := false -}}
    {{- range $field := list "caCertSecret" "caCertKey" "certSecret" "certKey" "keySecret" "keyKey" -}}
      {{- $raw := index $rawTls $field | default "" | toString -}}
      {{- if $raw -}}{{- $tlsFieldSet = true -}}{{- end -}}
    {{- end -}}
    {{- if and $tlsFieldSet (not $resolved.tlsEnabled) -}}
      {{- fail (printf "%s.tls fields require tls.enabled=true (or derived TLS from kafka.cluster.tls.enabled)" $bindingPath) -}}
    {{- end -}}
    {{- if $resolved.tlsEnabled -}}
      {{- if not $managed -}}
        {{- $caSecret := index $rawTls "caCertSecret" | default "" | toString -}}
        {{- if not $caSecret -}}
          {{- fail (printf "%s.tls.caCertSecret is required when tls.enabled=true for an external Kafka connection" $bindingPath) -}}
        {{- end -}}
        {{- include "ksvc.validate.secretName" (dict "value" $caSecret "path" (printf "%s.tls.caCertSecret" $bindingPath)) -}}
        {{- include "ksvc.validate.secretKey" (dict "value" ($resolved.tlsCaCertKey | toString) "path" (printf "%s.tls.caCertKey" $bindingPath)) -}}
        {{- $certSecret := index $rawTls "certSecret" | default "" | toString -}}
        {{- $keySecret := index $rawTls "keySecret" | default "" | toString -}}
        {{- if and $certSecret (not $keySecret) -}}
          {{- fail (printf "%s.tls.certSecret and %s.tls.keySecret must be provided together as a client certificate/key pair" $bindingPath $bindingPath) -}}
        {{- end -}}
        {{- if and $keySecret (not $certSecret) -}}
          {{- fail (printf "%s.tls.certSecret and %s.tls.keySecret must be provided together as a client certificate/key pair" $bindingPath $bindingPath) -}}
        {{- end -}}
        {{- if and $certSecret $keySecret -}}
          {{- include "ksvc.validate.secretName" (dict "value" $certSecret "path" (printf "%s.tls.certSecret" $bindingPath)) -}}
          {{- include "ksvc.validate.secretName" (dict "value" $keySecret "path" (printf "%s.tls.keySecret" $bindingPath)) -}}
          {{- include "ksvc.validate.secretKey" (dict "value" ($resolved.tlsCertKey | toString) "path" (printf "%s.tls.certKey" $bindingPath)) -}}
          {{- include "ksvc.validate.secretKey" (dict "value" ($resolved.tlsKeyKey | toString) "path" (printf "%s.tls.keyKey" $bindingPath)) -}}
        {{- end -}}
      {{- end -}}
    {{- end -}}

    {{- /* SASL fields require SASL and validate external references */ -}}
    {{- $saslFieldSet := false -}}
    {{- range $field := list "mechanism" "userSecret" "userKey" "passwordSecret" "passwordKey" -}}
      {{- $raw := index $rawSasl $field | default "" | toString -}}
      {{- if $raw -}}{{- $saslFieldSet = true -}}{{- end -}}
    {{- end -}}
    {{- if and $saslFieldSet (not $resolved.saslEnabled) -}}
      {{- fail (printf "%s.sasl fields require sasl.enabled=true (or derived SASL from kafka.cluster.auth.type=scram)" $bindingPath) -}}
    {{- end -}}
    {{- if $resolved.saslEnabled -}}
      {{- $mechanisms := list "PLAIN" "SCRAM-SHA-256" "SCRAM-SHA-512" -}}
      {{- if not (has $resolved.saslMechanism $mechanisms) -}}
        {{- fail (printf "%s.sasl.mechanism must be one of PLAIN, SCRAM-SHA-256, SCRAM-SHA-512 (got %v)" $bindingPath $resolved.saslMechanism) -}}
      {{- end -}}
      {{- if not $managed -}}
        {{- $userSecret := index $rawSasl "userSecret" | default "" | toString -}}
        {{- $passwordSecret := index $rawSasl "passwordSecret" | default "" | toString -}}
        {{- if not $userSecret -}}
          {{- fail (printf "%s.sasl.userSecret is required when sasl.enabled=true for an external Kafka connection" $bindingPath) -}}
        {{- end -}}
        {{- if not $passwordSecret -}}
          {{- fail (printf "%s.sasl.passwordSecret is required when sasl.enabled=true for an external Kafka connection" $bindingPath) -}}
        {{- end -}}
        {{- include "ksvc.validate.secretName" (dict "value" $userSecret "path" (printf "%s.sasl.userSecret" $bindingPath)) -}}
        {{- include "ksvc.validate.secretName" (dict "value" $passwordSecret "path" (printf "%s.sasl.passwordSecret" $bindingPath)) -}}
        {{- include "ksvc.validate.secretKey" (dict "value" ($resolved.saslUserKey | toString) "path" (printf "%s.sasl.userKey" $bindingPath)) -}}
        {{- include "ksvc.validate.secretKey" (dict "value" ($resolved.saslPasswordKey | toString) "path" (printf "%s.sasl.passwordKey" $bindingPath)) -}}
      {{- end -}}
    {{- end -}}

    {{- /* securityProtocol must agree with the effective TLS/SASL settings */ -}}
    {{- $expectedProtocol := "PLAINTEXT" -}}
    {{- if and $resolved.tlsEnabled $resolved.saslEnabled -}}
      {{- $expectedProtocol = "SASL_SSL" -}}
    {{- else if $resolved.tlsEnabled -}}
      {{- $expectedProtocol = "SSL" -}}
    {{- else if $resolved.saslEnabled -}}
      {{- $expectedProtocol = "SASL_PLAINTEXT" -}}
    {{- end -}}
    {{- if and $protocolSet (ne $protocolValue $expectedProtocol) -}}
      {{- fail (printf "%s.securityProtocol=%s contradicts the effective TLS/SASL settings (expected %s)" $bindingPath $protocolValue $expectedProtocol) -}}
    {{- end -}}

    {{- /* envNames validation and target collision checks */ -}}
    {{- $envNames := index $binding "envNames" | default dict -}}
    {{- if not (kindIs "map" $envNames) -}}{{- $envNames = dict -}}{{- end -}}
    {{- $allowedEnv := list "bootstrapServers" "securityProtocol" "saslMechanism" "saslUsername" "saslPassword" "sslCaCert" "sslCert" "sslKey" "topics" "sources" -}}
    {{- range $envKey, $_ := $envNames -}}
      {{- if not (has $envKey $allowedEnv) -}}
        {{- fail (printf "%s.envNames.%s is not a supported field (allowed: %s)" $bindingPath $envKey (join ", " $allowedEnv)) -}}
      {{- end -}}
    {{- end -}}
    {{- range $field := list "bootstrapServers" "securityProtocol" "saslMechanism" "saslUsername" "saslPassword" "sslCaCert" "sslCert" "sslKey" -}}
      {{- if and (hasKey $envNames $field) (not (kindIs "invalid" (index $envNames $field))) -}}
        {{- if not (kindIs "string" (index $envNames $field)) -}}
          {{- fail (printf "%s.envNames.%s must be a valid environment variable name (got %v)" $bindingPath $field (index $envNames $field)) -}}
        {{- end -}}
      {{- end -}}
    {{- end -}}
    {{- $seenTargets := dict -}}
    {{- $targetCount := 0 -}}
    {{- range $field := list "bootstrapServers" "securityProtocol" "saslMechanism" "saslUsername" "saslPassword" "sslCaCert" "sslCert" "sslKey" -}}
      {{- $target := index $resolved.envNames $field | default "" | toString -}}
      {{- if $target -}}
        {{- if not (regexMatch "^[A-Za-z_][A-Za-z0-9_]*$" $target) -}}
          {{- fail (printf "%s.envNames.%s must be a valid environment variable name (got %v)" $bindingPath $field $target) -}}
        {{- end -}}
        {{- if hasKey $seenTargets $target -}}
          {{- fail (printf "%s.envNames contains duplicate target %s" $bindingPath $target) -}}
        {{- end -}}
        {{- $_ := set $seenTargets $target true -}}
        {{- $targetCount = add $targetCount 1 -}}
      {{- end -}}
    {{- end -}}

    {{- $topicTargets := index $envNames "topics" | default dict -}}
    {{- if not (kindIs "map" $topicTargets) -}}
      {{- fail (printf "%s.envNames.topics must be a map (got %v)" $bindingPath $topicTargets) -}}
    {{- end -}}
    {{- $publishTopics := $kafka.topics | default dict -}}
    {{- range $topicKey := keys $topicTargets | sortAlpha -}}
      {{- $rawTarget := index $topicTargets $topicKey -}}
      {{- if not (kindIs "string" $rawTarget) -}}
        {{- fail (printf "%s.envNames.topics.%s must be a valid environment variable name (got %v)" $bindingPath $topicKey $rawTarget) -}}
      {{- end -}}
      {{- if not (hasKey $publishTopics $topicKey) -}}
        {{- fail (printf "%s.envNames.topics.%s references a topic that is not defined in kafka.topics" $bindingPath $topicKey) -}}
      {{- end -}}
      {{- $target := trim $rawTarget -}}
      {{- if $target -}}
        {{- if not (regexMatch "^[A-Za-z_][A-Za-z0-9_]*$" $target) -}}
          {{- fail (printf "%s.envNames.topics.%s must be a valid environment variable name (got %v)" $bindingPath $topicKey $target) -}}
        {{- end -}}
        {{- if hasKey $seenTargets $target -}}
          {{- fail (printf "%s.envNames contains duplicate target %s" $bindingPath $target) -}}
        {{- end -}}
        {{- $_ := set $seenTargets $target true -}}
        {{- $targetCount = add $targetCount 1 -}}
      {{- end -}}
    {{- end -}}

    {{- $sourceTargets := index $envNames "sources" | default dict -}}
    {{- if not (kindIs "map" $sourceTargets) -}}
      {{- fail (printf "%s.envNames.sources must be a map (got %v)" $bindingPath $sourceTargets) -}}
    {{- end -}}
    {{- $sources := $kafka.sources | default dict -}}
    {{- range $sourceKey := keys $sourceTargets | sortAlpha -}}
      {{- $rawTarget := index $sourceTargets $sourceKey -}}
      {{- if not (kindIs "string" $rawTarget) -}}
        {{- fail (printf "%s.envNames.sources.%s must be a valid environment variable name (got %v)" $bindingPath $sourceKey $rawTarget) -}}
      {{- end -}}
      {{- if not (hasKey $sources $sourceKey) -}}
        {{- fail (printf "%s.envNames.sources.%s references a source that is not defined in kafka.sources" $bindingPath $sourceKey) -}}
      {{- end -}}
      {{- $source := index $sources $sourceKey -}}
      {{- if not (and (kindIs "map" $source) (eq (toString (index $source "sink" | default "")) $svcKey)) -}}
        {{- fail (printf "%s.envNames.sources.%s references source '%s' which does not sink to service '%s'" $bindingPath $sourceKey $sourceKey $svcKey) -}}
      {{- end -}}
      {{- $target := trim $rawTarget -}}
      {{- if $target -}}
        {{- if not (regexMatch "^[A-Za-z_][A-Za-z0-9_]*$" $target) -}}
          {{- fail (printf "%s.envNames.sources.%s must be a valid environment variable name (got %v)" $bindingPath $sourceKey $target) -}}
        {{- end -}}
        {{- if hasKey $seenTargets $target -}}
          {{- fail (printf "%s.envNames contains duplicate target %s" $bindingPath $target) -}}
        {{- end -}}
        {{- $_ := set $seenTargets $target true -}}
        {{- $targetCount = add $targetCount 1 -}}
      {{- end -}}
    {{- end -}}
    {{- if and (eq $mode "env") (eq $targetCount 0) -}}
      {{- fail (printf "%s.envNames must set at least one variable name when mode=env" $bindingPath) -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- end }}
