{{- define "immich.serverDeployment" -}}
{{- $root := .context -}}
{{- $server := $root.Values.server -}}
{{- $pod := index $root.Values .component -}}
{{- $api := eq .component "server" -}}
{{- $configuration := include "immich.configuration" $root -}}
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ include "immich.componentName" (dict "context" $root "suffix" .component) }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "immich.labels" $root | nindent 4 }}
    app.kubernetes.io/component: {{ .component }}
  {{- with $pod.annotations }}
  annotations:
    {{- toYaml . | nindent 4 }}
  {{- end }}
spec:
  replicas: {{ $pod.replicas }}
  {{- with $pod.strategy }}
  strategy:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  selector:
    matchLabels:
      {{- include "immich.selectorLabels" $root | nindent 6 }}
      app.kubernetes.io/component: {{ .component }}
  template:
    metadata:
      labels:
        {{- include "immich.podLabels" (dict "context" $root "component" .component "values" .component "podLabels" $pod.podLabels) | nindent 8 }}
      {{- $checksum := "" }}
      {{- if $root.Values.config }}
      {{- $checksum = $configuration | sha256sum }}
      {{- end }}
      {{- if or $checksum $pod.podAnnotations }}
      annotations:
        {{- with $checksum }}
        checksum/config: {{ . }}
        {{- end }}
        {{- with $pod.podAnnotations }}
        {{- toYaml . | nindent 8 }}
        {{- end }}
      {{- end }}
    spec:
      enableServiceLinks: false
      automountServiceAccountToken: false
      {{- with $root.Values.imagePullSecrets }}
      imagePullSecrets:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $pod.runtimeClassName }}
      runtimeClassName: {{ . | quote }}
      {{- end }}
      {{- with $pod.priorityClassName }}
      priorityClassName: {{ . | quote }}
      {{- end }}
      {{- with $server.podSecurityContext }}
      securityContext:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $pod.resourceClaims }}
      resourceClaims:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $server.initContainers }}
      initContainers:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      containers:
        - name: {{ .component }}
          image: {{ include "immich.image" (dict "image" $server.image "context" $root) | quote }}
          imagePullPolicy: {{ $server.image.pullPolicy }}
          {{- with $server.securityContext }}
          securityContext:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- $serverEnv := include "immich.serverEnv" (dict "context" $root "component" .component) | fromYamlArray }}
          env:
            {{- concat $serverEnv (include "immich.env" (dict "env" $server.env "reserved" $serverEnv "component" "server") | fromYamlArray) | toYaml | nindent 12 }}
          {{- with $server.envFrom }}
          envFrom:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- if or $api $root.Values.monitoring.metrics.enabled }}
          ports:
            {{- if $api }}
            - name: http
              containerPort: 2283
              protocol: TCP
            {{- end }}
            {{- if $root.Values.monitoring.metrics.enabled }}
            {{- if $api }}
            - name: api-metrics
              containerPort: 8081
              protocol: TCP
            {{- end }}
            {{- if or (not $api) (not $root.Values.microservices.enabled) }}
            - name: worker-metrics
              containerPort: 8082
              protocol: TCP
            {{- end }}
            {{- end }}
          {{- end }}
          {{- if $api }}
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
          {{- end }}
          {{- with $pod.resources }}
          resources:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          volumeMounts:
            - name: data
              mountPath: /data
              {{- with $server.persistence.data.subPath }}
              subPath: {{ . | quote }}
              {{- end }}
            - name: cache
              mountPath: /cache
            {{- if include "immich.hasConfigFile" $root }}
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
        {{- if include "immich.hasConfigFile" $root }}
        - name: config
          configMap:
            name: {{ include "immich.configMapName" $root | quote }}
        {{- end }}
        {{- with $server.volumes }}
        {{- toYaml . | nindent 8 }}
        {{- end }}
      {{- with $pod.nodeSelector }}
      nodeSelector:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $pod.affinity }}
      affinity:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $pod.tolerations }}
      tolerations:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $pod.topologySpreadConstraints }}
      topologySpreadConstraints:
        {{- toYaml . | nindent 8 }}
      {{- end }}
{{- end }}
