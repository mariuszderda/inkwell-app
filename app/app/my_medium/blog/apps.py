from django.apps import AppConfig


class BlogConfig(AppConfig):
    default_auto_field = 'django.db.models.BigAutoField'
    name = 'blog'

    def ready(self):
        # Register authentication log receivers (blog/signals.py).
        from . import signals  # noqa: F401
