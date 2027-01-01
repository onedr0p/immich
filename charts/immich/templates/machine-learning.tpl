{{- if .Values.machineLearning.enabled -}}
{{- $ml := .Values.machineLearning -}}
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ include "immich.machineLearningName" . }}
  namespace: {{ .Release.Namespace }}
  labels:
    {{- include "immich.labels" . | nindent 4 }}
    app.kubernetes.io/component: machine-learning
  {{- with $ml.annotations }}
  annotations:
    {{- toYaml . | nindent 4 }}
  {{- end }}
spec:
  replicas: {{ $ml.replicas }}
  {{- with $ml.strategy }}
  strategy:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  selector:
    matchLabels:
      {{- include "immich.selectorLabels" . | nindent 6 }}
      app.kubernetes.io/component: machine-learning
  template:
    metadata:
      labels:
        {{- include "immich.podLabels" (dict "context" . "component" "machine-learning" "values" "machineLearning" "podLabels" $ml.podLabels) | nindent 8 }}
      {{- with $ml.podAnnotations }}
      annotations:
        {{- toYaml . | nindent 8 }}
      {{- end }}
    spec:
      enableServiceLinks: false
      automountServiceAccountToken: false
      {{- with .Values.imagePullSecrets }}
      imagePullSecrets:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $ml.runtimeClassName }}
      runtimeClassName: {{ . | quote }}
      {{- end }}
      {{- with $ml.priorityClassName }}
      priorityClassName: {{ . | quote }}
      {{- end }}
      {{- with $ml.podSecurityContext }}
      securityContext:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $ml.resourceClaims }}
      resourceClaims:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $ml.initContainers }}
      initContainers:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      containers:
        - name: machine-learning
          image: {{ include "immich.image" (dict "image" $ml.image "context" $) | quote }}
          imagePullPolicy: {{ $ml.image.pullPolicy }}
          {{- with $ml.securityContext }}
          securityContext:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- $mlEnv := list (dict "name" "IMMICH_PORT" "value" "3003") }}
          env:
            {{- concat $mlEnv (include "immich.env" (dict "env" $ml.env "reserved" $mlEnv "component" "machineLearning") | fromYamlArray) | toYaml | nindent 12 }}
          {{- with $ml.envFrom }}
          envFrom:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          ports:
            - name: http
              containerPort: 3003
              protocol: TCP
          {{- with $ml.livenessProbe }}
          livenessProbe:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $ml.readinessProbe }}
          readinessProbe:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $ml.startupProbe }}
          startupProbe:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          {{- with $ml.resources }}
          resources:
            {{- toYaml . | nindent 12 }}
          {{- end }}
          volumeMounts:
            - name: cache
              mountPath: /cache
            {{- with $ml.volumeMounts }}
            {{- toYaml . | nindent 12 }}
            {{- end }}
      volumes:
        - name: cache
          {{- with $ml.persistence.cache.existingClaim }}
          persistentVolumeClaim:
            claimName: {{ . | quote }}
          {{- else }}
          emptyDir: {}
          {{- end }}
        {{- with $ml.volumes }}
        {{- toYaml . | nindent 8 }}
        {{- end }}
      {{- with $ml.nodeSelector }}
      nodeSelector:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $ml.affinity }}
      affinity:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $ml.tolerations }}
      tolerations:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with $ml.topologySpreadConstraints }}
      topologySpreadConstraints:
        {{- toYaml . | nindent 8 }}
      {{- end }}
{{- end }}
