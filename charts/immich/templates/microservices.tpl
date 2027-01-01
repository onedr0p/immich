{{- if .Values.microservices.enabled -}}
{{ include "immich.serverDeployment" (dict "context" . "component" "microservices") }}
{{- end }}
