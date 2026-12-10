"""Konfiguracja gunicorna, wczytywana automatycznie z katalogu roboczego."""

import ipaddress

from gunicorn.glogging import Logger


def log_address(forwarded_for, remote_addr):
    """Adres klienta do logu dostępowego.

    Ostatni wpis X-Forwarded-For dopisuje Traefik, wcześniejsze może podrobić klient.
    Bez nagłówka (np. sondy Kubernetesa) zostaje adres połączenia.
    """
    candidate = forwarded_for.split(",")[-1].strip()
    try:
        return str(ipaddress.ip_address(candidate))
    except ValueError:
        return remote_addr


class ProxyLogger(Logger):
    """Log dostępowy z adresem klienta zamiast adresu Traefika."""

    def atoms(self, resp, req, environ, request_time):
        atoms = super().atoms(resp, req, environ, request_time)
        atoms["h"] = log_address(environ.get("HTTP_X_FORWARDED_FOR", ""), atoms["h"])
        return atoms


logger_class = ProxyLogger
