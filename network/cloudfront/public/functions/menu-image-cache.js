// Only a real picture is cached: a missing key answers with an error or, on
// the public distribution, with index.html.
function handler(event) {
    var response = event.response;
    var type = response.headers['content-type'];
    response.headers['x-content-type-options'] = { value: 'nosniff' };
    if (response.statusCode === 200 && type && type.value.indexOf('image/') === 0) {
        response.headers['cache-control'] = { value: 'public, max-age=31536000, immutable' };
    }
    return response;
}
