"""Waiting for several at the same time."""

from collections.abc import Callable, Iterable
from concurrent.futures import ThreadPoolExecutor

from django.utils import translation

AT_ONCE = 8


def side_by_side[T, R](
    do: Callable[[T], R], things: Iterable[T], *, at_once: int = AT_ONCE
) -> list[R]:
    """`do` with each of `things`; the answers are in their order. For what is mostly waiting,
    like the storage or Google's push service: ten of them take as long as one.

    Never for the database: a thread would open a connection of its own, outside of the
    transaction, and nobody closes it. All are done before the first error is raised."""
    things = list(things)
    if len(things) < 2 or at_once < 2:
        return [do(thing) for thing in things]
    language = translation.get_language()

    def one(thing: T) -> R:
        with translation.override(language):  # a thread begins without that of the request
            return do(thing)

    with ThreadPoolExecutor(min(at_once, len(things))) as threads:
        going = [threads.submit(one, thing) for thing in things]
    return [each.result() for each in going]
