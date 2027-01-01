{{- if not .Values.database.existingSecret -}}
{{- fail "database.existingSecret is required: the Secret holding the PostgreSQL connection URL" -}}
{{- end -}}
{{- if not .Values.redis.host -}}
{{- fail "redis.host is required: the hostname of the Redis-compatible server" -}}
{{- end -}}
{{- if and .Values.server.persistence.data.existingClaim .Values.server.persistence.data.volume -}}
{{- fail "server.persistence.data.existingClaim and server.persistence.data.volume are mutually exclusive" -}}
{{- end -}}
{{- if not (or .Values.server.persistence.data.existingClaim .Values.server.persistence.data.volume) -}}
{{- fail "server.persistence.data.existingClaim or server.persistence.data.volume is required: the library mounted at /data" -}}
{{- end -}}
{{- $location := dig "env" "IMMICH_MEDIA_LOCATION" "/data" .Values.server -}}
{{- if kindIs "map" $location -}}
{{- $location = $location.value -}}
{{- end -}}
{{- if not (regexMatch "^/data(/|$)" (clean (toString $location))) -}}
{{- fail "server.env.IMMICH_MEDIA_LOCATION must be /data or a folder below it, because the library is mounted at /data" -}}
{{- end -}}
{{ include "immich.serverDeployment" (dict "context" . "component" "server") }}
