"""The digital journal: books, their pages, and everything that lies on a page.

The app draws on the phone and works without internet; this is where it's kept. So every
row is known by the id the app gave it (`key`), and `revision` counts what changed for its
owner: the app asks for all that's newer than what it has (docs/journal-canvas.md).

Lengths are in millimetres of the paper, angles in radians, colours 0xAARRGGBB. What the app
sends and we don't know (a newer version of it) stays in `extra` and is given back as it came.
"""

import uuid

from django.conf import settings
from django.contrib.postgres.fields import ArrayField
from django.db import models

KEY_LENGTH = 80


class Shelf(models.Model):
    """One for everybody with a journal. Locked while something of theirs is written."""

    owner = models.OneToOneField(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, primary_key=True, related_name="shelf"
    )
    revision = models.BigIntegerField(default=0)

    def __str__(self) -> str:
        return f"{self.owner_id} at {self.revision}"


class Kept(models.Model):
    """What the app keeps here under a name of its own. Thrown away it stays as a name, so
    that the other devices hear of it."""

    id = models.UUIDField(primary_key=True, default=uuid.uuid7, editable=False)
    # No index of its own, here and below: another one starts with the same column.
    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="+", db_index=False
    )
    key = models.CharField(max_length=KEY_LENGTH)
    revision = models.BigIntegerField(default=0)
    removed_at = models.DateTimeField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)
    extra = models.JSONField(default=dict, blank=True)

    class Meta:
        abstract = True
        constraints = [
            models.UniqueConstraint(fields=["owner", "key"], name="%(class)s_key_of_owner")
        ]
        indexes = [models.Index(fields=["owner", "revision"], name="%(class)s_changes")]

    def __str__(self) -> str:
        return self.key


class Picture(Kept):
    """A file: a sticker cut out, a photo on a page, the ink of a stamp, paper, a cover."""

    file = models.FileField(max_length=200)
    content_type = models.CharField(max_length=40)
    size = models.PositiveIntegerField()  # bytes
    width = models.PositiveIntegerField()  # dots
    height = models.PositiveIntegerField()


# ------------------------------------------------------------------- books and pages ----


class Book(Kept):
    name = models.CharField(max_length=100)
    size = models.CharField(max_length=20)  # a5, b6, traveler, ...
    # Its cover. Pictures are known by their key.
    color = models.BigIntegerField()
    pattern = models.CharField(max_length=20, blank=True)
    sticker = models.CharField(max_length=KEY_LENGTH, blank=True)
    scattered = models.BooleanField(null=True)
    named = models.BooleanField(null=True)
    photo = models.CharField(max_length=KEY_LENGTH, blank=True)
    source = models.CharField(max_length=KEY_LENGTH, blank=True)
    part = ArrayField(models.FloatField(), size=4, null=True, blank=True)
    # In the bin since then. A page that was thrown away is there in a book of its own, which
    # says where it came from: that way nothing of it is lost until the bin is emptied.
    thrown_at = models.DateTimeField(null=True, blank=True)
    thrown_from = models.CharField(max_length=KEY_LENGTH, blank=True, default="", db_default="")
    thrown_place = models.PositiveIntegerField(null=True, blank=True)


class Page(Kept):
    class Kind(models.TextChoices):
        PAGE = "page"
        FRONT = "front", "cover"  # what was stuck on the cover of the book
        PATTERN = "pattern"  # how the pages of a planner are set out, by whoever changed it

    book = models.ForeignKey(
        Book,
        on_delete=models.CASCADE,
        null=True,
        blank=True,
        related_name="pages",
        db_index=False,
    )
    kind = models.CharField(max_length=10, choices=Kind.choices, default=Kind.PAGE)
    position = models.PositiveIntegerField(default=0)  # in the book
    # Of a planner: the day it's for, or the first one of the week or the month.
    day = models.DateField(null=True, blank=True)
    paper_color = models.BigIntegerField(null=True)
    ruling = models.CharField(max_length=20, blank=True)
    paper_photo = models.CharField(max_length=KEY_LENGTH, blank=True)
    # What someone took off the page that a planner puts on each; and of a pattern: from which
    # day on the pages are set out like it.
    gone = ArrayField(models.CharField(max_length=KEY_LENGTH), null=True, blank=True)
    since = models.DateField(null=True, blank=True)

    class Meta(Kept.Meta):
        ordering = ["position", "id"]
        indexes = [
            *Kept.Meta.indexes,
            models.Index(fields=["book", "position"], name="page_in_book"),
        ]


class Thing(models.Model):
    """One thing on a page: a strip of washi, a sticker, a photo, a drawing, a shape, words."""

    id = models.UUIDField(primary_key=True, default=uuid.uuid7, editable=False)
    page = models.ForeignKey(Page, on_delete=models.CASCADE, related_name="things", db_index=False)
    key = models.CharField(max_length=KEY_LENGTH)
    position = models.PositiveIntegerField()  # from the lowest to the topmost
    kind = models.CharField(max_length=20)
    group = models.CharField(max_length=KEY_LENGTH, blank=True)
    locked = models.BooleanField(null=True)
    printed = models.BooleanField(null=True)
    pale = models.BooleanField(null=True)  # a sticker in grey: a mood that wasn't chosen
    # In a planner, what someone changed: `place` or `all` when it still goes along with its row.
    flow = models.CharField(max_length=20, blank=True, default="", db_default="")
    # Where its middle is, how it's turned and sized, and its own size before that.
    x = models.FloatField(null=True)
    y = models.FloatField(null=True)
    turn = models.FloatField(null=True)
    scale = models.FloatField(null=True)
    width = models.FloatField(null=True)
    height = models.FloatField(null=True)
    # A sticker or a photo.
    picture = models.CharField(max_length=KEY_LENGTH, blank=True)
    look = models.CharField(max_length=20, blank=True)
    part = ArrayField(models.FloatField(), size=4, null=True, blank=True)
    tilt = models.FloatField(null=True)  # how far that part is turned on the photo
    # Cut with scissors: what's gone from the photo, each a list of closed lines on it from 0 to
    # 1; or, when it is what came out of one, its own lines and how its edge looks.
    holes = models.JSONField(null=True, blank=True)
    rims = ArrayField(models.CharField(max_length=20), null=True, blank=True)  # of each hole
    piece = models.JSONField(null=True, blank=True)
    edge = models.CharField(max_length=20, blank=True, default="", db_default="")
    # Washi: which roll, how it's torn, and the line it lies along.
    roll = models.CharField(max_length=KEY_LENGTH, blank=True)
    seed = models.BigIntegerField(null=True)
    line = ArrayField(models.FloatField(), null=True, blank=True)  # x, y, x, y, ...
    # A shape; `outline` when it was drawn by hand.
    form = models.CharField(max_length=20, blank=True)
    line_color = models.BigIntegerField(null=True)
    fill_color = models.BigIntegerField(null=True)
    blend_color = models.BigIntegerField(null=True)
    lean = models.CharField(max_length=20, blank=True)
    corner = models.FloatField(null=True)
    # Which corners of a box stay square: 1, 2, 4, 8 clockwise from the upper left, added up.
    square_corners = models.PositiveSmallIntegerField(null=True)
    line_width = models.FloatField(null=True)
    outline = ArrayField(models.FloatField(), null=True, blank=True)
    # Words; how they look is in `Lettering`.
    text = models.TextField(blank=True)
    fitted = models.BooleanField(null=True)
    hand = models.JSONField(null=True, blank=True)  # words by hand: as that of a `PlanEntry`
    extra = models.JSONField(default=dict, blank=True)

    class Meta:
        ordering = ["position"]
        indexes = [models.Index(fields=["page", "position"], name="thing_on_page")]

    def __str__(self) -> str:
        return f"{self.kind} {self.key}"


class Lettering(models.Model):
    """How words look."""

    thing = models.OneToOneField(
        Thing, on_delete=models.CASCADE, primary_key=True, related_name="lettering"
    )
    font = models.CharField(max_length=80, blank=True)
    size = models.FloatField(null=True)
    color = models.BigIntegerField(null=True)
    bold = models.BooleanField(null=True)
    italic = models.BooleanField(null=True)
    underline = models.BooleanField(null=True)
    strike = models.BooleanField(null=True)
    align = models.CharField(max_length=20, blank=True)
    rows = models.FloatField(null=True)
    spacing = models.FloatField(null=True)
    opacity = models.FloatField(null=True)
    edge = models.FloatField(null=True)
    edge_color = models.BigIntegerField(null=True)
    shadow = models.CharField(max_length=20, blank=True)
    shadow_color = models.BigIntegerField(null=True)
    back = models.CharField(max_length=20, blank=True)
    back_color = models.BigIntegerField(null=True)
    solid = models.BooleanField(null=True)  # handwriting in `color`, whatever pen it was
    extra = models.JSONField(default=dict, blank=True)

    def __str__(self) -> str:
        return self.font


class Stroke(models.Model):
    """One line of a drawing, drawn in one go. Its points are one list: a row for each of
    them would be millions, and nobody ever asks for one."""

    id = models.UUIDField(primary_key=True, default=uuid.uuid7, editable=False)
    thing = models.ForeignKey(
        Thing, on_delete=models.CASCADE, related_name="strokes", db_index=False
    )
    position = models.PositiveIntegerField()
    nib = models.CharField(max_length=20)
    color = models.BigIntegerField()
    size = models.FloatField(null=True)
    seed = models.BigIntegerField(null=True)
    stamp = models.CharField(max_length=KEY_LENGTH, blank=True)
    points = ArrayField(models.FloatField())  # x, y, x, y, ... from the middle of the thing
    pressures = ArrayField(models.FloatField(), null=True, blank=True)
    extra = models.JSONField(default=dict, blank=True)

    class Meta:
        ordering = ["position"]
        indexes = [models.Index(fields=["thing", "position"], name="stroke_of_thing")]

    def __str__(self) -> str:
        return self.nib


# --------------------------------------------------------------------------- planners ----
#
# What's planned is kept here, whatever it looks like: on a page there are only things that show
# it, named after their place (`plan.hour.0600`), and they can lie anywhere. Times are those of a
# clock on the wall, in minutes since midnight: a walk at six is at six wherever someone is.


class Planner(Kept):
    """A book whose pages have a date and are filled in; the key is that of the book. How its
    pages look, set once for all of them."""

    each = models.CharField(max_length=10)  # a page for each day, week, month or year
    title_font = models.CharField(max_length=80, blank=True)
    text_font = models.CharField(max_length=80, blank=True)
    color = models.BigIntegerField(null=True)
    soft_color = models.BigIntegerField(null=True)
    paper_color = models.BigIntegerField(null=True)
    ruling = models.CharField(max_length=20, blank=True)
    tick = models.CharField(max_length=20, blank=True)  # what's put in a box when it's done
    round_boxes = models.BooleanField(null=True)
    sections = ArrayField(models.CharField(max_length=20), null=True, blank=True)
    hours = ArrayField(models.PositiveSmallIntegerField(), null=True, blank=True)
    # Planners with smaller pages whose moods, habits and plans are on these as well. The app reads
    # them from there: nothing of theirs is kept twice, but for how the page looks.
    gathers = ArrayField(models.CharField(max_length=KEY_LENGTH), null=True, blank=True)
    # What someone calls the parts of a page: {"task": "To buy"}. Those that aren't in it have the
    # name the app gives them.
    names = models.JSONField(null=True, blank=True)
    # Days, figures and headings are there as they were written once: see `Penned`.
    penned = models.BooleanField(null=True)


class PlanEntry(Kept):
    """Something on a day of a planner: at an hour, to be done, or a note."""

    class Kind(models.TextChoices):
        PLAN = "plan"
        TASK = "task"
        NOTE = "note"

    planner = models.CharField(max_length=KEY_LENGTH)
    day = models.DateField()
    kind = models.CharField(max_length=10, choices=Kind.choices)
    text = models.TextField(blank=True)
    place = models.PositiveIntegerField(null=True, blank=True)  # which row
    begins = models.PositiveSmallIntegerField(null=True, blank=True)
    ends = models.PositiveSmallIntegerField(null=True, blank=True)
    done = models.BooleanField(null=True)
    remind = models.PositiveIntegerField(
        null=True, blank=True, help_text="The phone rings so many minutes before; null for never."
    )
    # One day of something that comes back: only when that day is another than the rest of them,
    # or ticked off; `skipped` when it isn't there on that one.
    routine = models.CharField(max_length=KEY_LENGTH, blank=True)
    skipped = models.BooleanField(null=True)
    # How the box before this task looks, where that's another than those of its planner:
    # {"box": {"picture": "emoji/🛒"}, "tick": {...}}, each like a `BoxIcon`.
    boxes = models.JSONField(null=True, blank=True)
    # As it was written by hand; `text` is what the phone read in it, empty until it did. On a
    # line 13.5 mm high, from left to right and down in steps of 1/20 mm, each point as how far
    # it is from the one before: {"rows": [[{"nib": "pen", "color": 4280762507,
    # "points": [30, 120, 4, -9, ...], "press": "4566"}]]}. Without a colour it has that of text.
    hand = models.JSONField(null=True, blank=True)

    class Meta(Kept.Meta):
        indexes = [
            *Kept.Meta.indexes,
            models.Index(fields=["owner", "day"], name="plan_entry_on_day"),
        ]


class Routine(Kept):
    """Something in a planner that comes back: every day, or on some days of the week. One row
    for all of them."""

    planner = models.CharField(max_length=KEY_LENGTH)
    kind = models.CharField(max_length=10, choices=PlanEntry.Kind.choices)
    text = models.TextField(blank=True)
    place = models.PositiveIntegerField(null=True, blank=True)
    begins = models.PositiveSmallIntegerField(null=True, blank=True)
    ends = models.PositiveSmallIntegerField(null=True, blank=True)
    remind = models.PositiveIntegerField(null=True, blank=True)
    weekdays = ArrayField(models.PositiveSmallIntegerField(), null=True, blank=True)  # Monday: 1
    since = models.DateField()
    until = models.DateField(null=True, blank=True)  # the last day
    boxes = models.JSONField(null=True, blank=True)  # as those of a `PlanEntry`
    hand = models.JSONField(null=True, blank=True)  # the same


class Habit(Kept):
    """What someone wants to do every day, in one planner: each has its own."""

    # None: from before every planner had its own. The app gives it to all of them.
    planner = models.CharField(max_length=KEY_LENGTH, blank=True, default="", db_default="")
    name = models.CharField(max_length=60)
    icon = models.CharField(max_length=20, blank=True)
    place = models.PositiveIntegerField(null=True, blank=True)
    since = models.DateField(null=True, blank=True)
    until = models.DateField(null=True, blank=True)  # the last day it was wanted


class HabitDay(Kept):
    """A habit of a planner was kept up on that day."""

    planner = models.CharField(max_length=KEY_LENGTH, blank=True, default="", db_default="")
    habit = models.CharField(max_length=KEY_LENGTH)
    day = models.DateField()


class Mood(Kept):
    """How a day was, in one planner: one of five, from very sad to very happy."""

    planner = models.CharField(max_length=KEY_LENGTH, blank=True, default="", db_default="")
    day = models.DateField()
    mood = models.CharField(max_length=20)


class Icon(Kept):
    """How a mood, a habit or the box before a task is shown: on every page of a planner, or, with
    a day, on that page only."""

    # A sticker, one of the app's own (`line/happy`, `tick/heart`) or an emoji (`emoji/...`).
    picture = models.CharField(max_length=KEY_LENGTH, blank=True)
    ratio = models.FloatField(null=True, blank=True)  # height / width of that sticker
    color = models.BigIntegerField(null=True, blank=True)  # none: that of the planner
    chosen_color = models.BigIntegerField(null=True, blank=True)
    planner = models.CharField(max_length=KEY_LENGTH, blank=True)
    day = models.DateField(null=True, blank=True)

    class Meta(Kept.Meta):
        abstract = True


class MoodIcon(Icon):
    mood = models.CharField(max_length=20)


class HabitIcon(Icon):
    habit = models.CharField(max_length=KEY_LENGTH)


class BoxIcon(Icon):
    part = models.CharField(max_length=20)  # the empty `box`, or the `tick` when it's done
    alone = models.BooleanField(default=False)  # the tick is there in place of the box


class Penned(Kept):
    """A word someone wrote by hand once, for wherever it is on the pages of their planners: a day,
    a month, a heading, or one of the ten figures."""

    word = models.CharField(max_length=100)
    hand = models.JSONField()  # as that of a `PlanEntry`


# ------------------------------------------------------------------ the collection ----


class Sticker(Kept):
    """Cut out of a photo. Its picture has the same key."""

    ratio = models.FloatField()  # height / width


class Stamp(Kept):
    """Made from a photo. Its picture has the same key."""


class Washi(Kept):
    """Of one's own: stickers in a row along the strip."""

    color = models.BigIntegerField()
    pictures = ArrayField(models.CharField(max_length=KEY_LENGTH))
    size = models.FloatField()
    gap = models.FloatField()
    lay = models.CharField(max_length=20)


class Paper(Kept):
    """Made from a photo. Its picture has the same key, until it got another one: then the app
    says in `extra` what that's called, as a picture never changes under its name."""

    average = models.BigIntegerField()
    strength = models.FloatField()


class Layout(Kept):
    """A page set out ahead. Its things are a pattern to copy, so they're kept as one."""

    name = models.CharField(max_length=100)
    width = models.FloatField()
    height = models.FloatField()
    things = models.JSONField(default=list)


class Palette(Kept):
    """The colours someone mixed, the newest first. One for everybody (`own`)."""

    colors = ArrayField(models.BigIntegerField())


class Tagging(Kept):
    """The hashtags of a sticker, washi, stamp or paper, whose name is the key."""

    words = ArrayField(models.CharField(max_length=40))


class Post(Kept):
    """Who can see a page (its key is that of the page), and what's said about it. A page
    without one is private. Once it's public and its picture is here, it's in the feed as an
    `Item` of its own kind (`apps.journal.showing`)."""

    public = models.BooleanField(default=False)
    # Who it's for when that's neither everyone nor nobody else: one of `FOR_SOME`.
    sight = models.CharField(max_length=10, blank=True, default="", db_default="")
    # Whom the app chose: [{"handle": ..., "name": ...}, ...]. Who is let in by now is with the
    # item (`apps.people`); what changes here is done there (`showing`).
    people = models.JSONField(
        default=list, blank=True, db_default=models.Value([], models.JSONField())
    )
    words = models.TextField(blank=True)
    tags = ArrayField(models.CharField(max_length=50), default=list, blank=True)
    # The page as it was last shown: the key of a `Picture`; a small one is `<key>_s`.
    photo = models.CharField(max_length=KEY_LENGTH, blank=True)
    # The pages after it, in the same post: [{"page": key, "photo": key of its picture}, ...].
    more = models.JSONField(default=list, blank=True)
    # Where there's something on each page, for others to set out a page like it; or null.
    layouts = models.JSONField(default=list, blank=True)
    # Whether others can see how it was made: its `Recording`, or from before there were any
    # a picture of its stages, `<key>_m`.
    making = models.BooleanField(default=False)
    # What each page was made with, counted by the app: a list of rows for each, or null. How
    # they look is in one picture for each page, `<key>_u`.
    used = models.JSONField(default=list, blank=True)
    unlisted = models.BooleanField(default=False)  # others don't see what was used
    shown_as = models.UUIDField(null=True, blank=True)  # the id the app chose for the item
    creation = models.ForeignKey(
        "collection.Item", on_delete=models.SET_NULL, null=True, related_name="journal_pages"
    )

    FOR_SOME = ("selected", "followers", "unlisted")

    @property
    def is_for(self) -> str:
        """As `Item.visibility`. An app that doesn't know of `sight` takes it for private."""
        return "public" if self.public else self.sight or "private"

    @property
    def chosen(self) -> list[str]:
        return [one["handle"] for one in self.people]


class Label(Kept):
    """What a page is called and the day it's about, to find it again; the key is that of the
    page. Without one it's of the day it was begun. One with a tab is seen at the top too."""

    name = models.CharField(max_length=100, blank=True)
    day = models.DateField(null=True, blank=True)
    tab = models.CharField(max_length=20, blank=True, default="", db_default="")  # its colour
    tab_text = models.CharField(max_length=40, blank=True, default="", db_default="")
    # The page this one was written in answer to, when that one came back.
    answers = models.CharField(max_length=KEY_LENGTH, blank=True, default="", db_default="")


class Recall(Kept):
    """A page that comes back on a day someone chose ("Take me back here"). The phone rings for
    it by itself. It's about the whole page, or about things on it that show it's there."""

    page = models.CharField(max_length=KEY_LENGTH)
    things = ArrayField(models.CharField(max_length=KEY_LENGTH), default=list, blank=True)
    day = models.DateField()
    at = models.PositiveSmallIntegerField()  # minutes since midnight, by the clock of the phone
    yearly = models.BooleanField(null=True)
    words = models.TextField(blank=True)  # to oneself, for that day; nobody else sees it
    since = models.DateField(null=True, blank=True)  # the day it was set
    seen = models.DateField(null=True, blank=True)  # the last of its days that's done with


class RollUse(Kept):
    """Washi that went with pages torn out, in millimetres; the key is its roll. What's
    still on a page is counted there."""

    used = models.FloatField()


class Recording(models.Model):
    """How a page was made, all of it: one piece for each time it was open on a phone. The
    app writes it and the app plays it; here it's kept as it came, and never changes."""

    id = models.UUIDField(primary_key=True, default=uuid.uuid7, editable=False)
    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="+", db_index=False
    )
    page = models.CharField(max_length=KEY_LENGTH)
    key = models.CharField(max_length=KEY_LENGTH)
    began = models.BigIntegerField()  # milliseconds since 1970, by the clock of the phone
    data = models.BinaryField()  # JSON, gzipped
    size = models.PositiveIntegerField()  # of `data`, in bytes
    seconds = models.PositiveIntegerField(
        default=0, help_text="Spent on the page, without the pauses (`recordings.seconds_in`)."
    )
    # The pictures that are to be seen in it, also those that were taken away again.
    pictures = ArrayField(models.CharField(max_length=KEY_LENGTH), default=list, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["began", "id"]
        constraints = [
            models.UniqueConstraint(fields=["owner", "key"], name="recording_key_of_owner")
        ]
        indexes = [models.Index(fields=["owner", "page", "began"], name="recording_of_page")]

    def __str__(self) -> str:
        return self.key


# ------------------------------------------------------------------- shown on a profile ----


class Made(models.Model):
    """A sticker, postage stamp, ink stamp or washi of someone's own, on their profile for
    others to see. How it looks is never copied: it's read from what they keep, so a washi
    changed later is changed here, and one thrown away is gone here too."""

    class Kind(models.TextChoices):
        STICKER = "sticker"
        POSTAGE = "postage"  # kept as a sticker
        STAMP = "stamp"
        WASHI = "washi"

    id = models.UUIDField(primary_key=True, default=uuid.uuid7, editable=False)
    owner = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="made_things",
        db_index=False,
    )
    kind = models.CharField(max_length=10, choices=Kind.choices)
    key = models.CharField(max_length=KEY_LENGTH)
    usable = models.BooleanField(default=False, help_text="Others may take it for their pages.")
    # Null once it isn't shown any more: who took it still knows whose it is.
    shown_at = models.DateTimeField(null=True, blank=True)
    taken_down_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        constraints = [models.UniqueConstraint(fields=["owner", "key"], name="made_once_shown")]
        indexes = [models.Index(fields=["owner", "-shown_at"], name="made_on_profile")]

    def __str__(self) -> str:
        return f"{self.kind} of {self.owner_id}"


class Taking(models.Model):
    """Someone took a thing of another to use on their pages; there it's called `key`."""

    made = models.ForeignKey(Made, on_delete=models.CASCADE, related_name="takings", db_index=False)
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="+")
    key = models.CharField(max_length=KEY_LENGTH)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [models.UniqueConstraint(fields=["made", "user"], name="taken_once")]

    def __str__(self) -> str:
        return f"{self.user_id} took {self.made_id}"
