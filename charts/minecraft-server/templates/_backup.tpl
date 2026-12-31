{{- define "minecraft-server.backupContainer" -}}
{{- $env := .Values.backup.env | default dict }}
{{- if and (eq (toString $env.BACKUP_METHOD) "restic") (not .Values.backup.secrets) (not $env.RESTIC_REPOSITORY) }}
{{- fail "backup.enabled needs a destination: list a Secret containing RESTIC_REPOSITORY in backup.secrets" }}
{{- end }}
- name: backup
  image: "{{ .Values.backup.image.repository }}:{{ .Values.backup.image.tag }}"
  imagePullPolicy: {{ .Values.backup.image.pullPolicy }}
  command:
    - /bin/bash
    - -c
    - |
      trap 'kill $! 2>/dev/null; exit 0' TERM
      while true; do
        backup loop & wait $!
        echo "Backup process stopped, retrying in 5 minutes"
        sleep 300 & wait $!
      done
  {{- with .Values.securityContext }}
  securityContext:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with .Values.backup.secrets }}
  envFrom:
    {{- range . }}
    - secretRef:
        {{- if kindIs "string" . }}
        name: {{ . | quote }}
        {{- else }}
        name: {{ .name | quote }}
        {{- if .optional }}
        optional: true
        {{- end }}
        {{- end }}
    {{- end }}
  {{- end }}
  env:
    {{- if not (hasKey $env "RESTIC_HOST") }}
    - name: RESTIC_HOST
      value: {{ include "minecraft-server.fullname" . | quote }}
    {{- end }}
    {{- if not (hasKey $env "POST_BACKUP_SCRIPT") }}
    - name: POST_BACKUP_SCRIPT
      value: |
        [ -z "$HEALTHCHECK_URL" ] || curl -fsS -m 10 --retry 5 -o /dev/null "$HEALTHCHECK_URL/$1" || echo "Could not send the backup alert ping"
    {{- end }}
    {{- range $name, $value := $env }}
    {{- if not (kindIs "invalid" $value) }}
    - name: {{ $name }}
      value: {{ ternary (toString (int64 (ternary $value 0 (kindIs "float64" $value)))) (toString $value) (kindIs "float64" $value) | quote }}
    {{- end }}
    {{- end }}
  resources:
    {{- toYaml .Values.backup.resources | nindent 4 }}
  volumeMounts:
    - name: data
      mountPath: /data
      readOnly: true
    {{- with .Values.backup.extraVolumeMounts }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
{{- end }}
