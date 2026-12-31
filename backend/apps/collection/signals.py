"""What others may want to know about the collection."""

from django.dispatch import Signal

# With `creation_id`: it got materials, or gave one back.
materials_changed = Signal()
