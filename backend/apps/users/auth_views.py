"""Fixes on top of django-allauth headless views. Mounted ahead of allauth's own URLs."""

import secrets
from typing import Any

from allauth.headless.account.inputs import ResetPasswordKeyInput
from allauth.headless.account.views import ResetPasswordView as AllauthResetPasswordView
from allauth.headless.internal.restkit.response import ErrorResponse
from django.http import HttpRequest, HttpResponse

# Longer than any user code, so it can never be matched.
_NO_CODE = secrets.token_hex(16)


class ResetPasswordView(AllauthResetPasswordView):
    """Password reset by code, safe for unknown email addresses.

    For an email without an account, allauth starts a code flow but never generates a
    code, and then crashes (500) comparing the submitted key against `None` (allauth
    65.22). Here such a flow answers exactly like a wrong code: 400 and one attempt
    used up, so responses don't reveal whether an account exists.
    """

    def _unknown_account(self) -> bool:
        return bool(self.process and not self.process.user)

    def get_input_kwargs(self) -> dict:
        kwargs = super().get_input_kwargs()
        if self._unknown_account():
            kwargs["code"] = _NO_CODE
        return kwargs

    def get(self, request: HttpRequest, *args: Any, **kwargs: Any) -> HttpResponse:
        if not self._unknown_account():
            return super().get(request, *args, **kwargs)
        key = request.headers.get("X-Password-Reset-Key", "")
        input = ResetPasswordKeyInput({"key": key}, code=_NO_CODE)
        input.is_valid()
        self.process.record_invalid_attempt()
        return ErrorResponse(request, input=input)
