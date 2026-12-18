{{- define "immich.networkPolicy.cidr" -}}
{{ . }}/{{ ternary "128" "32" (contains ":" .) }}
{{- end -}}

{{- define "immich.networkPolicy.calicoSelector" -}}
{{- $labels := list "projectcalico.org/orchestrator == 'k8s'" }}
{{- range $key, $value := . }}
{{- $labels = append $labels (printf "%s == '%s'" $key $value) }}
{{- end }}
{{- join " && " $labels }}
{{- end -}}

{{- define "immich.networkPolicy.ciliumLabels" -}}
k8s:io.kubernetes.pod.namespace: {{ .namespace | quote }}
{{- range $key, $value := .podSelector }}
{{ $key | quote }}: {{ $value | quote }}
{{- end }}
{{- end -}}

{{- define "immich.networkPolicy.serverPorts" -}}
{{- $ports := list 2283 }}
{{- if .Values.metrics.enabled }}
{{- $ports = concat $ports (list 8081 8082) }}
{{- end }}
{{- toJson $ports }}
{{- end -}}

{{- define "immich.networkPolicy.default" -}}
{{- $root := .root }}
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: {{ include "immich.serverName" $root }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "immich.labels" $root | nindent 4 }}
    app.kubernetes.io/component: server
spec:
  podSelector:
    matchLabels:
      {{- toYaml .server | nindent 6 }}
  policyTypes:
    - Ingress
    - Egress
  ingress:
    - ports:
        {{- range .serverPorts }}
        - port: {{ . }}
          protocol: TCP
        {{- end }}
  egress:
    {{- include "immich.networkPolicy.defaultDNSEgress" .dns | nindent 4 }}
    {{- range list .postgres .redis }}
    - to:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: {{ .namespace | quote }}
          {{- with .podSelector }}
          podSelector:
            matchLabels:
              {{- toYaml . | nindent 14 }}
          {{- end }}
      ports:
        - port: {{ .port }}
          protocol: TCP
    {{- end }}
    {{- if $root.Values.machineLearning.enabled }}
    - to:
        - podSelector:
            matchLabels:
              {{- toYaml .machineLearning | nindent 14 }}
      ports:
        - port: 3003
          protocol: TCP
    {{- end }}
    {{- with .egressPorts }}
    {{- include "immich.networkPolicy.defaultPortsEgress" . | nindent 4 }}
    {{- end }}
{{- if $root.Values.machineLearning.enabled }}
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: {{ include "immich.machineLearningName" $root }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "immich.labels" $root | nindent 4 }}
    app.kubernetes.io/component: machine-learning
spec:
  podSelector:
    matchLabels:
      {{- toYaml .machineLearning | nindent 6 }}
  policyTypes:
    - Ingress
    - Egress
  ingress:
    - from:
        - podSelector:
            matchLabels:
              {{- toYaml .server | nindent 14 }}
        - podSelector:
            matchLabels:
              {{- toYaml .test | nindent 14 }}
      ports:
        - port: 3003
          protocol: TCP
  egress:
    {{- include "immich.networkPolicy.defaultDNSEgress" .dns | nindent 4 }}
    {{- with .egressPorts }}
    {{- include "immich.networkPolicy.defaultPortsEgress" . | nindent 4 }}
    {{- end }}
{{- end }}
{{- end -}}

{{- define "immich.networkPolicy.defaultDNSEgress" -}}
- to:
    - namespaceSelector:
        matchLabels:
          kubernetes.io/metadata.name: {{ .namespace | quote }}
      podSelector:
        matchLabels:
          {{- toYaml .podSelector | nindent 10 }}
    {{- range .nodeLocalAddresses }}
    - ipBlock:
        cidr: {{ include "immich.networkPolicy.cidr" . | quote }}
    {{- end }}
  ports:
    - port: 53
      protocol: UDP
    - port: 53
      protocol: TCP
{{- end -}}

{{- define "immich.networkPolicy.defaultPortsEgress" -}}
- ports:
    {{- range . }}
    - port: {{ . }}
      protocol: TCP
    {{- end }}
{{- end -}}

{{- define "immich.networkPolicy.cilium" -}}
{{- $root := .root }}
apiVersion: cilium.io/v2
kind: CiliumNetworkPolicy
metadata:
  name: {{ include "immich.serverName" $root }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "immich.labels" $root | nindent 4 }}
    app.kubernetes.io/component: server
spec:
  endpointSelector:
    matchLabels:
      {{- toYaml .server | nindent 6 }}
  ingress:
    - fromEntities:
        - all
      toPorts:
        - ports:
            {{- range .serverPorts }}
            - port: {{ . | quote }}
              protocol: TCP
            {{- end }}
  egress:
    {{- include "immich.networkPolicy.ciliumDNSEgress" .dns | nindent 4 }}
    {{- range list .postgres .redis }}
    - toEndpoints:
        - matchLabels:
            {{- include "immich.networkPolicy.ciliumLabels" . | nindent 12 }}
      toPorts:
        - ports:
            - port: {{ .port | quote }}
              protocol: TCP
    {{- end }}
    {{- if $root.Values.machineLearning.enabled }}
    - toEndpoints:
        - matchLabels:
            {{- toYaml .machineLearning | nindent 12 }}
      toPorts:
        - ports:
            - port: "3003"
              protocol: TCP
    {{- end }}
    {{- with .egressPorts }}
    {{- include "immich.networkPolicy.ciliumPortsEgress" . | nindent 4 }}
    {{- end }}
{{- if $root.Values.machineLearning.enabled }}
---
apiVersion: cilium.io/v2
kind: CiliumNetworkPolicy
metadata:
  name: {{ include "immich.machineLearningName" $root }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "immich.labels" $root | nindent 4 }}
    app.kubernetes.io/component: machine-learning
spec:
  endpointSelector:
    matchLabels:
      {{- toYaml .machineLearning | nindent 6 }}
  ingress:
    - fromEndpoints:
        - matchLabels:
            {{- toYaml .server | nindent 12 }}
        - matchLabels:
            {{- toYaml .test | nindent 12 }}
      toPorts:
        - ports:
            - port: "3003"
              protocol: TCP
  egress:
    {{- include "immich.networkPolicy.ciliumDNSEgress" .dns | nindent 4 }}
    {{- with .egressPorts }}
    {{- include "immich.networkPolicy.ciliumPortsEgress" . | nindent 4 }}
    {{- end }}
{{- end }}
{{- end -}}

{{- define "immich.networkPolicy.ciliumDNSPorts" -}}
- ports:
    - port: "53"
      protocol: UDP
    - port: "53"
      protocol: TCP
{{- end -}}

{{- define "immich.networkPolicy.ciliumDNSEgress" -}}
- toEndpoints:
    - matchLabels:
        {{- include "immich.networkPolicy.ciliumLabels" . | nindent 8 }}
  toPorts:
    {{- include "immich.networkPolicy.ciliumDNSPorts" . | nindent 4 }}
{{- if .nodeLocalAddresses }}
- toEntities:
    - host
  toPorts:
    {{- include "immich.networkPolicy.ciliumDNSPorts" . | nindent 4 }}
{{- end }}
{{- end -}}

{{- define "immich.networkPolicy.ciliumPortsEgress" -}}
- toEntities:
    - all
  toPorts:
    - ports:
        {{- range . }}
        - port: {{ . | quote }}
          protocol: TCP
        {{- end }}
{{- end -}}

{{- define "immich.networkPolicy.calico" -}}
{{- $root := .root }}
apiVersion: projectcalico.org/v3
kind: NetworkPolicy
metadata:
  name: {{ include "immich.serverName" $root }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "immich.labels" $root | nindent 4 }}
    app.kubernetes.io/component: server
spec:
  selector: {{ include "immich.networkPolicy.calicoSelector" .server | quote }}
  types:
    - Ingress
    - Egress
  ingress:
    - action: Allow
      protocol: TCP
      destination:
        ports:
          {{- range .serverPorts }}
          - {{ . }}
          {{- end }}
  egress:
    {{- include "immich.networkPolicy.calicoDNSEgress" .dns | trim | nindent 4 }}
    {{- range list .postgres .redis }}
    - action: Allow
      protocol: TCP
      destination:
        namespaceSelector: {{ printf "kubernetes.io/metadata.name == '%s'" .namespace | quote }}
        selector: {{ include "immich.networkPolicy.calicoSelector" .podSelector | quote }}
        ports:
          - {{ .port }}
    {{- end }}
    {{- if $root.Values.machineLearning.enabled }}
    - action: Allow
      protocol: TCP
      destination:
        selector: {{ include "immich.networkPolicy.calicoSelector" .machineLearning | quote }}
        ports:
          - 3003
    {{- end }}
    {{- with .egressPorts }}
    {{- include "immich.networkPolicy.calicoPortsEgress" . | nindent 4 }}
    {{- end }}
{{- if $root.Values.machineLearning.enabled }}
---
apiVersion: projectcalico.org/v3
kind: NetworkPolicy
metadata:
  name: {{ include "immich.machineLearningName" $root }}
  namespace: {{ $root.Release.Namespace }}
  labels:
    {{- include "immich.labels" $root | nindent 4 }}
    app.kubernetes.io/component: machine-learning
spec:
  selector: {{ include "immich.networkPolicy.calicoSelector" .machineLearning | quote }}
  types:
    - Ingress
    - Egress
  ingress:
    {{- range list .server .test }}
    - action: Allow
      protocol: TCP
      source:
        selector: {{ include "immich.networkPolicy.calicoSelector" . | quote }}
      destination:
        ports:
          - 3003
    {{- end }}
  egress:
    {{- include "immich.networkPolicy.calicoDNSEgress" .dns | trim | nindent 4 }}
    {{- with .egressPorts }}
    {{- include "immich.networkPolicy.calicoPortsEgress" . | nindent 4 }}
    {{- end }}
{{- end }}
{{- end -}}

{{- define "immich.networkPolicy.calicoDNSEgress" -}}
{{- range $protocol := list "UDP" "TCP" }}
- action: Allow
  protocol: {{ $protocol }}
  destination:
    namespaceSelector: {{ printf "kubernetes.io/metadata.name == '%s'" $.namespace | quote }}
    selector: {{ include "immich.networkPolicy.calicoSelector" $.podSelector | quote }}
    ports:
      - 53
{{- range $.nodeLocalAddresses }}
- action: Allow
  protocol: {{ $protocol }}
  destination:
    nets:
      - {{ include "immich.networkPolicy.cidr" . | quote }}
    ports:
      - 53
{{- end }}
{{- end }}
{{- end -}}

{{- define "immich.networkPolicy.calicoPortsEgress" -}}
- action: Allow
  protocol: TCP
  destination:
    ports:
      {{- range . }}
      - {{ . }}
      {{- end }}
{{- end -}}

{{- if .Values.networkPolicy.enabled }}
{{- $np := .Values.networkPolicy }}
{{- $type := $np.type }}
{{- if eq $type "auto" }}
{{- $type = "default" }}
{{- if .Capabilities.APIVersions.Has "cilium.io/v2/CiliumNetworkPolicy" }}
{{- $type = "cilium" }}
{{- else if .Capabilities.APIVersions.Has "projectcalico.org/v3/NetworkPolicy" }}
{{- $type = "calico" }}
{{- end }}
{{- end }}
{{- $selector := include "immich.selectorLabels" . | fromYaml }}
{{- $context := dict
  "root" .
  "server" (merge (dict "app.kubernetes.io/component" "server") $selector)
  "machineLearning" (merge (dict "app.kubernetes.io/component" "machine-learning") $selector)
  "test" (dict "app.kubernetes.io/instance" .Release.Name "app.kubernetes.io/component" "test")
  "serverPorts" (include "immich.networkPolicy.serverPorts" . | fromJsonArray)
  "egressPorts" $np.egressPorts
  "dns" (dict "namespace" $np.dns.namespace "podSelector" ($np.dns.podSelector | default (dict "k8s-app" "kube-dns")) "nodeLocalAddresses" $np.dns.nodeLocalAddresses)
  "postgres" (dict "namespace" ($np.postgres.namespace | default .Release.Namespace) "podSelector" $np.postgres.podSelector "port" (int $np.postgres.port))
  "redis" (dict "namespace" ($np.redis.namespace | default .Release.Namespace) "podSelector" $np.redis.podSelector "port" (int ($np.redis.port | default .Values.redis.port)))
}}
{{- include (printf "immich.networkPolicy.%s" $type) $context }}
{{- with $np.extraEgress }}
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: {{ include "immich.componentName" (dict "context" $ "suffix" "extra-egress") }}
  namespace: {{ $.Release.Namespace }}
  labels:
    {{- include "immich.labels" $ | nindent 4 }}
spec:
  podSelector:
    matchLabels:
      {{- toYaml $selector | nindent 6 }}
  policyTypes:
    - Egress
  egress:
    {{- toYaml . | nindent 4 }}
{{- end }}
{{- end }}
