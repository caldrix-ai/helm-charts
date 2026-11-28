{{/*
The chart's name, truncated to the 63 characters a DNS label allows.
*/}}
{{- define "caldrix.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
The full name: fullnameOverride, else the release name when it already contains the chart's name, else
<release>-<name>; truncated to 63 characters.
*/}}
{{- define "caldrix.fullname" -}}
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

{{/*
The chart label: <name>-<version>.
*/}}
{{- define "caldrix.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
The common labels.
*/}}
{{- define "caldrix.labels" -}}
helm.sh/chart: {{ include "caldrix.chart" . }}
{{ include "caldrix.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
The selector labels.
*/}}
{{- define "caldrix.selectorLabels" -}}
app.kubernetes.io/name: {{ include "caldrix.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
The ServiceAccount's name.
*/}}
{{- define "caldrix.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "caldrix.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
The image reference: <repository>@<digest> when image.digest is set, else <repository>:<tag>, the tag
defaulting to <appVersion>.
*/}}
{{- define "caldrix.image" -}}
{{- if .Values.image.digest }}
{{- printf "%s@%s" .Values.image.repository .Values.image.digest }}
{{- else }}
{{- printf "%s:%s" .Values.image.repository (default .Chart.AppVersion .Values.image.tag) }}
{{- end }}
{{- end }}

{{/*
The container's args, a YAML list: serve <model> --host 0.0.0.0 --port 8425 --backend <backend>, then
--ctx <context> when set, then model.extraArgs verbatim. Each value is one element.
*/}}
{{- define "caldrix.args" -}}
{{- $args := list "serve" (toString .Values.model.name) "--host" "0.0.0.0" "--port" "8425" "--backend" .Values.model.backend }}
{{- with .Values.model.context }}
{{- $args = concat $args (list "--ctx" (toString .)) }}
{{- end }}
{{- $args = concat $args .Values.model.extraArgs }}
{{- toYaml $args }}
{{- end }}

{{/*
The values rules that fail the render by name (the GPU, replica and secret rules).
*/}}
{{- define "caldrix.validate" -}}
{{- $backend := .Values.model.backend }}
{{- if and (ne $backend "cpu") (not .Values.gpu.enabled) }}
{{- fail (printf "caldrix: model.backend %s needs gpu.enabled: true (the pod must request the node's GPU)" $backend) }}
{{- end }}
{{- if and (eq $backend "cpu") .Values.gpu.enabled }}
{{- fail "caldrix: gpu.enabled requests a GPU that model.backend cpu does not use; set model.backend to hip or nvidia" }}
{{- end }}
{{- if and (eq $backend "hip") (not .Values.gpu.rocm.hostPath) }}
{{- fail "caldrix: model.backend hip needs gpu.rocm.hostPath (the node's ROCm, mounted read-only)" }}
{{- end }}
{{- if and (ne $backend "hip") .Values.gpu.rocm.hostPath }}
{{- fail "caldrix: gpu.rocm.hostPath is read by model.backend hip only; unset it for this backend" }}
{{- end }}
{{- if and (eq $backend "nvidia") (not (hasPrefix "nvidia.com/" .Values.gpu.resource)) }}
{{- fail "caldrix: model.backend nvidia needs gpu.resource nvidia.com/gpu or another nvidia.com/ resource (the default, amd.com/gpu, is the AMD one)" }}
{{- end }}
{{- if and (gt (int .Values.replicaCount) 1) .Values.persistence.enabled (not (has "ReadWriteMany" .Values.persistence.accessModes)) }}
{{- fail "caldrix: replicaCount above 1 needs persistence.accessModes to include ReadWriteMany, or persistence.enabled: false (one ReadWriteOnce volume has one writer)" }}
{{- end }}
{{- if and .Values.huggingface.token .Values.huggingface.existingSecret }}
{{- fail "caldrix: set huggingface.token or huggingface.existingSecret, not both" }}
{{- end }}
{{- if and .Values.persistence.existingClaim (not .Values.persistence.enabled) }}
{{- fail "caldrix: persistence.existingClaim needs persistence.enabled: true (with it false the model cache is an emptyDir and the claim is never mounted)" }}
{{- end }}
{{- if and .Values.ingress.enabled (not .Values.ingress.hosts) }}
{{- fail "caldrix: ingress.enabled needs at least one ingress.hosts entry (an Ingress with no rules routes nothing)" }}
{{- end }}
{{- end }}

{{/*
A probe from probes.<kind>: httpGet GET /healthz on the http port, a user httpGet merged over it (its keys win, so
the probe carries one httpGet), then the other keys as given.
*/}}
{{- define "caldrix.probe" -}}
{{- $get := mergeOverwrite (dict "path" "/healthz" "port" "http") (deepCopy (default dict .httpGet)) }}
{{- toYaml (dict "httpGet" $get) }}
{{- with omit . "httpGet" }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{/*
The volumePermissions chown's owner, <uid>:<gid>: podSecurityContext.runAsUser (else the image's 10001), and
podSecurityContext.fsGroup, else runAsGroup, else 10001.
*/}}
{{- define "caldrix.volumeOwner" -}}
{{- $psc := .Values.podSecurityContext }}
{{- $uid := hasKey $psc "runAsUser" | ternary $psc.runAsUser 10001 }}
{{- $gid := 10001 }}
{{- if hasKey $psc "fsGroup" }}{{ $gid = $psc.fsGroup }}{{ else if hasKey $psc "runAsGroup" }}{{ $gid = $psc.runAsGroup }}{{ end }}
{{- printf "%d:%d" (int $uid) (int $gid) }}
{{- end }}
