"""Authentication audit logs, consumed by Wazuh (password-guessing detection).

Records go to stdout as JSON (LOGGING in settings.py); the Wazuh agent on
each node reads them from /var/log/containers/.
"""

import logging

from django.contrib.auth.signals import user_logged_in, user_login_failed
from django.dispatch import receiver

logger = logging.getLogger("blog.auth")

# Usernames are at most 150 characters; truncate anything longer so a
# client cannot flood the logs with a huge "username".
# Field names "srcip" and "srcuser" are deliberate: Wazuh maps these JSON keys
# to its standard fields (GeoIP lookup, same_srcip correlation, firewall-drop).
MAX_USERNAME_LENGTH = 150


def client_ip(request):
    """Return the client IP address.

    The app runs behind Traefik, which appends the client address to the end
    of X-Forwarded-For. Use the last entry: earlier ones may have been sent by
    the client itself, the last one comes from Traefik. Without the header
    (e.g. traffic from inside the cluster) fall back to REMOTE_ADDR.
    """
    if request is None:
        return None
    forwarded = request.META.get("HTTP_X_FORWARDED_FOR", "")
    if forwarded:
        return forwarded.split(",")[-1].strip()
    return request.META.get("REMOTE_ADDR")


@receiver(user_login_failed)
def log_login_failed(sender, credentials, request=None, **kwargs):
    # Django already masks the password in `credentials`; we only take the username.
    username = str(credentials.get("username", ""))[:MAX_USERNAME_LENGTH]
    logger.warning(
        "Login failed",
        extra={
            "event": "login_failed",
            "srcuser": username,
            "srcip": client_ip(request),
        },
    )


@receiver(user_logged_in)
def log_login_succeeded(sender, request, user, **kwargs):
    logger.info(
        "Login succeeded",
        extra={
            "event": "login_succeeded",
            "srcuser": user.get_username(),
            "srcip": client_ip(request),
        },
    )
