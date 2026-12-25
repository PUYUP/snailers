export default {
  fetch(request) {
    const { pathname, search } = new URL(request.url);
    return Response.redirect(`https://snailog.com${pathname}${search}`, 301);
  },
};
