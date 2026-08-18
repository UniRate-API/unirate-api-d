/**
 * Exception hierarchy for the UniRate API client.
 *
 * All errors thrown by the client derive from $(D UniRateException), so a
 * caller can catch that one type to handle every failure, or catch a more
 * specific subclass to branch on the HTTP status semantics.
 */
module unirate.errors;

import std.format : format;

/// Base type for every error the client can raise.
class UniRateException : Exception
{
    this(string msg, string file = __FILE__, size_t line = __LINE__)
    {
        super(msg, file, line);
    }
}

/// Raised on HTTP 401 — the API key is missing or invalid.
class AuthenticationException : UniRateException
{
    this(string msg = "Missing or invalid API key",
         string file = __FILE__, size_t line = __LINE__)
    {
        super(msg, file, line);
    }
}

/// Raised on HTTP 429 — the account has exceeded its request quota.
class RateLimitException : UniRateException
{
    this(string msg = "Rate limit exceeded",
         string file = __FILE__, size_t line = __LINE__)
    {
        super(msg, file, line);
    }
}

/// Raised on HTTP 404 — an unknown currency code or no data available.
class InvalidCurrencyException : UniRateException
{
    this(string msg = "Currency not found or no data available",
         string file = __FILE__, size_t line = __LINE__)
    {
        super(msg, file, line);
    }
}

/// Raised on HTTP 400 — malformed date or other invalid request parameters.
class InvalidDateException : UniRateException
{
    this(string msg = "Invalid request parameters",
         string file = __FILE__, size_t line = __LINE__)
    {
        super(msg, file, line);
    }
}

/**
 * Raised for any other non-success HTTP response — most notably HTTP 403 on
 * the Pro-gated historical endpoints when called with a free-tier key, and
 * HTTP 503 when the service is unavailable.
 *
 * The originating status code and (trimmed) response body are exposed so the
 * caller can inspect them.
 */
class APIException : UniRateException
{
    /// The HTTP status code that produced this error.
    immutable int statusCode;

    /// The (whitespace-trimmed) response body, if any.
    immutable string responseBody;

    this(int statusCode, string responseBody,
         string file = __FILE__, size_t line = __LINE__)
    {
        this.statusCode = statusCode;
        this.responseBody = responseBody;
        immutable detail = responseBody.length ? ": " ~ responseBody : "";
        super(format("UniRate API error (status %d)%s", statusCode, detail), file, line);
    }
}
