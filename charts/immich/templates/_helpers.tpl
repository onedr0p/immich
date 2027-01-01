{{- define "immich.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "immich.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{- define "immich.componentName" -}}
{{- printf "%s-%s" (include "immich.fullname" .context | trunc (int (sub 62 (len .suffix))) | trimSuffix "-") .suffix }}
{{- end }}

{{- define "immich.serverName" -}}
{{- include "immich.componentName" (dict "context" . "suffix" "server") }}
{{- end }}

{{- define "immich.machineLearningName" -}}
{{- include "immich.componentName" (dict "context" . "suffix" "machine-learning") }}
{{- end }}

{{- define "immich.podLabels" -}}
{{- $labels := merge (dict "app.kubernetes.io/component" .component) (include "immich.selectorLabels" .context | fromYaml) -}}
{{- range $key, $_ := .podLabels }}
{{- if hasKey $labels $key }}
{{- fail (printf "%s.podLabels.%s is set by the chart" $.values $key) }}
{{- end }}
{{- end }}
{{- toYaml (merge $labels (.podLabels | default dict)) }}
{{- end }}

{{- define "immich.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "immich.labels" -}}
helm.sh/chart: {{ include "immich.chart" . }}
{{ include "immich.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{- define "immich.selectorLabels" -}}
app.kubernetes.io/name: {{ include "immich.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "immich.alertRuleLabels" -}}
{{- toYaml (merge .labels .context.Values.monitoring.prometheusRule.additionalRuleLabels) }}
{{- end }}

{{- define "immich.image" -}}
{{- $image := .image -}}
{{- $tag := $image.tag | default .context.Chart.AppVersion -}}
{{- with $image.variant -}}
{{- $tag = printf "%s-%s" $tag . -}}
{{- end -}}
{{- $ref := printf "%s:%s" $image.repository $tag -}}
{{- with $image.digest -}}
{{- $ref = printf "%s@%s" $ref . -}}
{{- end -}}
{{- $ref -}}
{{- end }}

{{- define "immich.configMapName" -}}
{{- .Values.existingConfigMap | default (include "immich.componentName" (dict "context" . "suffix" "config")) -}}
{{- end }}

{{- define "immich.hasConfigFile" -}}
{{- if or .Values.config .Values.existingConfigMap -}}true{{- end -}}
{{- end }}

{{- define "immich.machineLearningUrl" -}}
{{- printf "http://%s:%d" (include "immich.machineLearningName" .) (int .Values.machineLearning.service.port) -}}
{{- end }}

{{- define "immich.configuration" -}}
{{- if and .Values.config .Values.existingConfigMap -}}
{{- fail "config and existingConfigMap are mutually exclusive" -}}
{{- end -}}
{{- $config := .Values.config | default dict -}}
{{- $secrets := dict
  "oauth.clientSecret" (or (dig "oauth" "clientSecret" "" $config) (get $config "oauth.clientSecret"))
  "notifications.smtp.transport.password" (or (dig "notifications" "smtp" "transport" "password" "" $config) (get $config "notifications.smtp.transport.password"))
  "notifications.apprise.password" (or (dig "notifications" "apprise" "password" "" $config) (get $config "notifications.apprise.password"))
-}}
{{- range $path := keys $secrets | sortAlpha -}}
{{- if get $secrets $path -}}
{{- fail (printf "config.%s is a secret, and config is stored in a ConfigMap. Set %s in server.env from a Secret instead." $path (printf "IMMICH_CONFIG_%s" ($path | replace "." "_" | snakecase | upper))) -}}
{{- end -}}
{{- end -}}
{{- if and .Values.machineLearning.enabled (or (hasKey (dig "machineLearning" dict $config) "urls") (hasKey $config "machineLearning.urls")) -}}
{{- fail "config.machineLearning.urls is set by the chart to its machine learning Service. Remove it, or set machineLearning.enabled to false." -}}
{{- end -}}
{{- toYaml $config -}}
{{- end }}

{{- define "immich.serverEnv" -}}
{{- $root := .context -}}
- name: DB_URL
  valueFrom:
    secretKeyRef:
      name: {{ $root.Values.database.existingSecret | quote }}
      key: {{ $root.Values.database.key | quote }}
- name: REDIS_HOSTNAME
  value: {{ $root.Values.redis.host | quote }}
- name: REDIS_PORT
  value: {{ $root.Values.redis.port | quote }}
{{- if $root.Values.redis.existingSecret }}
- name: REDIS_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ $root.Values.redis.existingSecret | quote }}
      key: {{ $root.Values.redis.key | quote }}
{{- end }}
- name: IMMICH_PORT
  value: "2283"
{{- if include "immich.hasConfigFile" $root }}
- name: IMMICH_CONFIG_FILE
  value: /config/config.yaml
{{- end }}
{{- if $root.Values.machineLearning.enabled }}
- name: IMMICH_CONFIG_MACHINE_LEARNING_URLS
  value: {{ list (include "immich.machineLearningUrl" $root) | toJson | quote }}
{{- end }}
{{- if $root.Values.monitoring.metrics.enabled }}
- name: IMMICH_TELEMETRY_INCLUDE
  value: all
- name: IMMICH_API_METRICS_PORT
  value: "8081"
- name: IMMICH_MICROSERVICES_METRICS_PORT
  value: "8082"
{{- end }}
{{- if $root.Values.microservices.enabled }}
- name: IMMICH_WORKERS_INCLUDE
  value: {{ ternary "api" "" (eq .component "server") | quote }}
- name: IMMICH_WORKERS_EXCLUDE
  value: {{ ternary "" "api" (eq .component "server") | quote }}
{{- end }}
{{- end }}

{{- define "immich.env" -}}
{{- range $name, $value := .env }}
{{- range $.reserved }}
{{- if eq .name $name }}
{{- fail (printf "%s.env.%s is set by the chart from its other values" $.component $name) }}
{{- end }}
{{- end }}
- name: {{ $name | quote }}
  {{- if kindIs "map" $value }}
  {{- toYaml $value | nindent 2 }}
  {{- else }}
  value: {{ toString $value | quote }}
  {{- end }}
{{- end }}
{{- end }}
