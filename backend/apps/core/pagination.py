from rest_framework import pagination


class CursorPagination(pagination.CursorPagination):
    """
    Cursor pagination is the default: O(1) per page on large tables and stable under
    concurrent inserts (no skipped/duplicated rows for infinite-scroll lists on mobile).
    Views that need it can still opt into page-number pagination explicitly.
    """

    ordering = "-created_at"
    page_size_query_param = "page_size"
    max_page_size = 100
