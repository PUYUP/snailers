from typing import Any

from allauth.account.adapter import DefaultAccountAdapter
from allauth.account.models import EmailAddress
from allauth.socialaccount.adapter import DefaultSocialAccountAdapter
from allauth.socialaccount.models import SocialLogin
from django.http import HttpRequest

from apps.users.models import User


class AccountAdapter(DefaultAccountAdapter):
    """Hook point for signup policy (allow-lists, invite codes, maintenance mode, ...)."""

    def is_open_for_signup(self, request: HttpRequest) -> bool:
        from django.conf import settings

        return getattr(settings, "ACCOUNT_ALLOW_SIGNUP", True)


class SocialAccountAdapter(DefaultSocialAccountAdapter):
    """Takes the email address from Google and nothing else.

    A name on snailog is public, so it stays empty until its owner writes one, as after signing
    up by email. The rest of what Google sends (real name, picture, language) isn't kept.
    """

    def populate_user(
        self, request: HttpRequest, sociallogin: SocialLogin, data: dict[str, Any]
    ) -> User:
        user: User = super().populate_user(request, sociallogin, data)
        user.name = ""
        sociallogin.account.extra_data = {"email": user.email}
        return user

    def pre_social_login(self, request: HttpRequest, sociallogin: SocialLogin) -> None:
        """Someone signed up by email, never typed the code, and now comes with Google.

        Google has checked the address, so no code is needed anymore. Whoever set the password
        never showed that the address is theirs, so that password goes first.
        """
        user = sociallogin.user
        if not sociallogin.is_existing or sociallogin.account.pk:
            return
        checked = {a.email.lower() for a in sociallogin.email_addresses if a.verified}
        for address in EmailAddress.objects.filter(user=user, verified=False):
            if address.email.lower() in checked:
                user.set_unusable_password()
                user.save(update_fields=["password"])
                address.set_verified()
