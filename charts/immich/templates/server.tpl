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
{{- $configuration := include "immich.configuration" . -}}
{{- $server := .Values.server -}}
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ include "immich.serverName" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "immich.labels" . | nindent 4 }}
    app.kubernetes.io/component: server
  {{- with $server.annotations }}
  annotations:
    {{- toYaml . | nindent 4 }}
  {{- end }}
spec:
  replicas: {{ $server.replicas }}
  {{- with $server.strategy }}
  strategy:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  selector:
    matchLabels:
      {{- include "immich.selectorLabels" . | nindent 6 }}
      app.kubernetes.io/component: server
  template:
    metadata:
      labels:
        {{- include "immich.podLabels" (dict "context" . "component" "server" "values" "server" "podLabels" $server.podLabels) | nindent 8 }}
      {{- $checksum := "" }}
      {{- if .Values.config }}
      {{- $checksum = $configuration | sha256sum }}
      {{- end }}
      {{- if or $checksum $server.podAnnotations }}
      annotations:
        {{- with $checksum }}
        checksum/config: {{ . }}
        {{- end }}
        {{- with $server.podAnnotations }}
        {{- toYaml . | nindent 8 }}
        {{- end }}
      {{- end }}
    spec:
      enableServiceLinks: false
      automountServiceAccountToken: false
      {{- with .Values.imagePullSecrets }}
      imagePullSecrets:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $server.runtimeClassName }}
      runtimeClassName: {{ . | quote }}
      {{- end }}
      {{- with $server.priorityClassName }}
      priorityClassName: {{ . | quote }}
      {{- end }}
      {{- with $server.podSecurityContext }}
      securityContext:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $server.resourceClaims }}
      resourceClaims:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $server.initContainers }}
      initContainers:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      containers:
        - name: server
          image: {{ include "immich.image" (dict "image" $server.image "context" $) | quote }}
          imagePullPolicy: {{ $server.image.pullPolicy }}
          {{- with $server.securityContext }}
          securityContext:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- $serverEnv := include "immich.serverEnv" . | fromYamlArray }}
          env:
            {{- concat $serverEnv (include "immich.env" (dict "env" $server.env "reserved" $serverEnv "component" "server") | fromYamlArray) | toYaml | nindent 12 }}
          {{- with $server.envFrom }}
          envFrom:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          ports:
            - name: http
              containerPort: 2283
              protocol: TCP
            {{- if .Values.metrics.enabled }}
            - name: api-metrics
              containerPort: 8081
              protocol: TCP
            - name: worker-metrics
              containerPort: 8082
              protocol: TCP
            {{- end }}
          {{- with $server.livenessProbe }}
          livenessProbe:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $server.readinessProbe }}
          readinessProbe:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $server.startupProbe }}
          startupProbe:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $server.resources }}
          resources:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          volumeMounts:
            - name: data
              mountPath: /data
            - name: cache
              mountPath: /cache
            {{- if include "immich.hasConfigFile" . }}
            - name: config
              mountPath: /config
              readOnly: true
            {{- end }}
            {{- with $server.volumeMounts }}
            {{- toYaml . | nindent 12 }}
            {{- end }}
      volumes:
        - name: data
          {{- with $server.persistence.data.volume }}
          {{- toYaml . | nindent 10 }}
          {{- else }}
          persistentVolumeClaim:
            claimName: {{ $server.persistence.data.existingClaim | quote }}
          {{- end }}
        - name: cache
          {{- with $server.persistence.cache.existingClaim }}
          persistentVolumeClaim:
            claimName: {{ . | quote }}
          {{- else }}
          emptyDir: {}
          {{- end }}
        {{- if include "immich.hasConfigFile" . }}
        - name: config
          configMap:
            name: {{ include "immich.configMapName" . | quote }}
        {{- end }}
        {{- with $server.volumes }}
        {{- toYaml . | nindent 8 }}
        {{- end }}
      {{- with $server.nodeSelector }}
      nodeSelector:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $server.affinity }}
      affinity:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $server.tolerations }}
      tolerations:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $server.topologySpreadConstraints }}
      topologySpreadConstraints:
        {{- toYaml . | nindent 8 }}
      {{- end }}
