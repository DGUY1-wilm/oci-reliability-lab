# Settings for the program that runs the web app.

# Gunicorn settings live here (not in the systemd unit) because systemd treats
# '%' as a specifier, which would mangle the access log format.
bind = "0.0.0.0:8080"
workers = 2
timeout = 30
accesslog = "-"  # stdout -> journald
errorlog = "-"
# %(D)s = request time in microseconds -> latency SLI can be computed from logs
access_log_format = '%(h)s "%(r)s" %(s)s %(b)sB %(D)sus'
