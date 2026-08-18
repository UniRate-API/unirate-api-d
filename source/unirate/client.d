/**
 * The UniRate API client.
 *
 * Uses only the D standard library — $(D std.net.curl) for HTTP and
 * $(D std.json) for decoding — so it has zero third-party dependencies.
 *
 * ---
 * import unirate;
 *
 * auto client = new Client("your-api-key");
 * double rate = client.getRate("USD", "EUR");
 * double eur  = client.convert(100, "USD", "EUR");
 * ---
 */
module unirate.client;

import core.time : Duration, seconds;

import std.array : appender;
import std.json : JSONValue, JSONType, parseJSON;
import std.string : strip, toUpper;
import std.uri : encodeComponent;

import unirate.errors;
import unirate.models;

/// The released client version. Exposed so callers/tests can assert it.
enum clientVersion = "0.1.0";

/// The production UniRate API base URL.
enum defaultBaseUrl = "https://api.unirateapi.com";

/// The default per-request timeout.
Duration defaultTimeout() @safe pure nothrow @nogc
{
    return 30.seconds;
}

/// A raw HTTP response: status code plus body.
struct Response
{
    int status;
    string content;
}

/**
 * A pluggable HTTP transport. The default implementation uses
 * $(D std.net.curl); tests inject their own delegate to run without a
 * network. It receives the fully-qualified URL and the request headers and
 * must return the status code and response body.
 */
alias Transport = Response delegate(string url, string[string] headers);

/**
 * Optional per-call extras for the `format` and `callback` query parameters
 * defined by the API. Most callers can ignore this; note the typed methods
 * always decode JSON, so requesting a non-JSON `format` will fail to parse.
 */
struct CallOptions
{
    string format;
    string callback;
}

/// The UniRate API client. Construct one with an API key.
final class Client
{
    private string apiKey;
    private string baseUrl;
    private Duration timeout;
    private string userAgent;
    private Transport transport;

    /**
     * Create a client.
     *
     * Params:
     *   apiKey    = your UniRate API key
     *   timeout   = per-request timeout (default 30s)
     *   baseUrl   = override the API base URL (mainly for tests)
     *   transport = inject a custom HTTP transport (mainly for tests); when
     *               null the default $(D std.net.curl)-based transport is used
     */
    this(string apiKey,
         Duration timeout = defaultTimeout(),
         string baseUrl = defaultBaseUrl,
         Transport transport = null)
    {
        this.apiKey = apiKey;
        this.timeout = timeout;
        this.baseUrl = stripTrailingSlash(baseUrl);
        this.userAgent = "unirate-d/" ~ clientVersion;
        this.transport = transport is null
            ? (string url, string[string] headers) => curlTransport(url, headers, this.timeout)
            : transport;
    }

    // ---- Current rates -----------------------------------------------------

    /// Current exchange rate from `from` to `to`. Codes are uppercased.
    double getRate(string from, string to, CallOptions opts = CallOptions.init)
    {
        string[string] q;
        q["from"] = from.toUpper;
        q["to"] = to.toUpper;
        applyOptions(q, opts);
        auto json = requestJson("/api/rates", q);
        return asDouble(fieldOrThrow(json, "rate"));
    }

    /// All current rates for the given base currency (default USD).
    double[string] getAllRates(string from = "USD", CallOptions opts = CallOptions.init)
    {
        string[string] q;
        q["from"] = from.toUpper;
        applyOptions(q, opts);
        auto json = requestJson("/api/rates", q);
        return toRateMap(json, "rates");
    }

    /// Convert `amount` from one currency to another at the current rate.
    double convert(double amount, string from, string to, CallOptions opts = CallOptions.init)
    {
        string[string] q;
        q["from"] = from.toUpper;
        q["to"] = to.toUpper;
        q["amount"] = formatAmount(amount);
        applyOptions(q, opts);
        auto json = requestJson("/api/convert", q);
        return asDouble(fieldOrThrow(json, "result"));
    }

    /// The list of supported currency codes.
    string[] getSupportedCurrencies(CallOptions opts = CallOptions.init)
    {
        string[string] q;
        applyOptions(q, opts);
        auto json = requestJson("/api/currencies", q);
        return toStringArray(json, "currencies");
    }

    // ---- Historical data (Pro-gated: 403 on the free tier) -----------------

    /// Historical rate for a single from/to pair on `date` (YYYY-MM-DD).
    double getHistoricalRate(string date, string from, string to, CallOptions opts = CallOptions.init)
    {
        string[string] q;
        q["date"] = date;
        q["amount"] = "1";
        q["from"] = from.toUpper;
        q["to"] = to.toUpper;
        applyOptions(q, opts);
        auto json = requestJson("/api/historical/rates", q);
        return asDouble(fieldOrThrow(json, "rate"));
    }

    /// All historical rates for a base currency on `date`.
    double[string] getHistoricalRates(string date, string base = "USD", CallOptions opts = CallOptions.init)
    {
        string[string] q;
        q["date"] = date;
        q["amount"] = "1";
        q["from"] = base.toUpper;
        applyOptions(q, opts);
        auto json = requestJson("/api/historical/rates", q);
        return toRateMap(json, "rates");
    }

    /// Convert `amount` using the rate from a specific historical `date`.
    double convertHistorical(double amount, string from, string to, string date,
                             CallOptions opts = CallOptions.init)
    {
        string[string] q;
        q["date"] = date;
        q["amount"] = formatAmount(amount);
        q["from"] = from.toUpper;
        q["to"] = to.toUpper;
        applyOptions(q, opts);
        auto json = requestJson("/api/historical/rates", q);
        return asDouble(fieldOrThrow(json, "result"));
    }

    /**
     * A range of historical rates between two dates (max 5-year span).
     * Pass an empty `currencies` array for all currencies.
     */
    TimeSeriesData getTimeSeries(string startDate, string endDate,
                                 double amount = 1, string base = "USD",
                                 string[] currencies = null,
                                 CallOptions opts = CallOptions.init)
    {
        string[string] q;
        q["start_date"] = startDate;
        q["end_date"] = endDate;
        q["amount"] = formatAmount(amount);
        q["base"] = base.toUpper;
        if (currencies.length)
        {
            auto app = appender!string;
            foreach (i, c; currencies)
            {
                if (i)
                    app ~= ",";
                app ~= c.toUpper;
            }
            q["currencies"] = app.data;
        }
        applyOptions(q, opts);
        auto json = requestJson("/api/historical/timeseries", q);
        return parseTimeSeries(json);
    }

    /// Per-currency historical coverage.
    HistoricalLimits getHistoricalLimits(CallOptions opts = CallOptions.init)
    {
        string[string] q;
        applyOptions(q, opts);
        auto json = requestJson("/api/historical/limits", q);
        return parseHistoricalLimits(json);
    }

    // ---- VAT ---------------------------------------------------------------

    /// VAT data for every supported country.
    VatRatesResponse getVatRates(CallOptions opts = CallOptions.init)
    {
        string[string] q;
        applyOptions(q, opts);
        auto json = requestJson("/api/vat/rates", q);
        return parseVatRatesResponse(json);
    }

    /// VAT data for a single ISO-3166 alpha-2 country code (e.g. "DE").
    VatCountryResponse getVatRate(string country, CallOptions opts = CallOptions.init)
    {
        string[string] q;
        q["country"] = country.toUpper;
        applyOptions(q, opts);
        auto json = requestJson("/api/vat/rates", q);
        VatCountryResponse r;
        r.country = strOr(json, "country");
        if (auto p = "vat_data" in json)
            r.vatData = parseVatRate(*p);
        return r;
    }

    // ---- Internals ---------------------------------------------------------

    private JSONValue requestJson(string path, string[string] params)
    {
        auto resp = transport(buildUrl(path, params), commonHeaders());
        if (resp.status < 200 || resp.status >= 300)
            throw mapStatus(resp.status, resp.content);
        try
            return parseJSON(resp.content);
        catch (Exception e)
            throw new UniRateException("Failed to parse response JSON: " ~ e.msg);
    }

    private string[string] commonHeaders()
    {
        return [
            "Accept": "application/json",
            "User-Agent": userAgent,
        ];
    }

    private string buildUrl(string path, string[string] params)
    {
        auto app = appender!string;
        app ~= baseUrl;
        app ~= path;
        app ~= "?";
        bool first = true;
        void add(string key, string value)
        {
            if (!first)
                app ~= "&";
            first = false;
            app ~= encodeComponent(key);
            app ~= "=";
            app ~= encodeComponent(value);
        }

        foreach (key, value; params)
            add(key, value);
        add("api_key", apiKey);
        return app.data;
    }

    private void applyOptions(ref string[string] q, CallOptions opts)
    {
        if (opts.format.length)
            q["format"] = opts.format;
        if (opts.callback.length)
            q["callback"] = opts.callback;
    }
}

// ---- Free helpers ----------------------------------------------------------

private string stripTrailingSlash(string s)
{
    while (s.length && s[$ - 1] == '/')
        s = s[0 .. $ - 1];
    return s;
}

/// Render a float for a query string without spurious trailing zeros.
private string formatAmount(double value)
{
    import std.math : floor, isFinite, abs;
    import std.conv : to;
    import std.format : format;

    if (isFinite(value) && value == floor(value) && abs(value) < 1e15)
        return to!string(cast(long) value);
    return format("%s", value);
}

private JSONValue fieldOrThrow(JSONValue json, string key)
{
    if (auto p = key in json)
        return *p;
    throw new UniRateException("Response missing expected field '" ~ key ~ "'");
}

private double[string] toRateMap(JSONValue json, string key)
{
    double[string] out_;
    if (auto p = key in json)
    {
        if (p.type == JSONType.object)
            foreach (code, value; p.object)
                out_[code] = asDouble(value);
    }
    return out_;
}

private string[] toStringArray(JSONValue json, string key)
{
    string[] out_;
    if (auto p = key in json)
    {
        if (p.type == JSONType.array)
            foreach (item; p.array)
                if (item.type == JSONType.string)
                    out_ ~= item.str;
    }
    return out_;
}

private TimeSeriesData parseTimeSeries(JSONValue json)
{
    TimeSeriesData ts;
    if (auto p = "amount" in json)
        ts.amount = asDouble(*p);
    ts.base = strOr(json, "base");
    ts.startDate = strOr(json, "start_date");
    ts.endDate = strOr(json, "end_date");
    ts.totalDays = intOr(json, "total_days");
    if (auto p = "currencies" in json)
        if (p.type == JSONType.array)
            foreach (item; p.array)
                if (item.type == JSONType.string)
                    ts.currencies ~= item.str;
    if (auto p = "data" in json)
        if (p.type == JSONType.object)
            foreach (date, inner; p.object)
            {
                double[string] row;
                if (inner.type == JSONType.object)
                    foreach (code, value; inner.object)
                        row[code] = asDouble(value);
                ts.data[date] = row;
            }
    return ts;
}

private HistoricalLimits parseHistoricalLimits(JSONValue json)
{
    HistoricalLimits limits;
    limits.totalCurrencies = intOr(json, "total_currencies");
    limits.dataSource = strOr(json, "data_source");
    if (auto p = "currencies" in json)
        if (p.type == JSONType.object)
            foreach (code, obj; p.object)
            {
                HistoricalLimit lim;
                lim.earliestDate = strOr(obj, "earliest_date");
                lim.latestDate = strOr(obj, "latest_date");
                lim.totalDays = intOr(obj, "total_days");
                lim.description = strOr(obj, "description");
                limits.currencies[code] = lim;
            }
    return limits;
}

private VatRatesResponse parseVatRatesResponse(JSONValue json)
{
    VatRatesResponse r;
    r.date = strOr(json, "date");
    r.totalCountries = intOr(json, "total_countries");
    if (auto p = "vat_rates" in json)
        if (p.type == JSONType.object)
            foreach (code, obj; p.object)
                r.vatRates[code] = parseVatRate(obj);
    return r;
}

/// The default HTTP transport, backed by libcurl via $(D std.net.curl).
private Response curlTransport(string url, string[string] headers, Duration timeout)
{
    import std.net.curl : HTTP, CurlException;

    try
    {
        auto http = HTTP();
        http.url = url;
        http.operationTimeout = timeout;
        foreach (name, value; headers)
            http.addRequestHeader(name, value);

        ubyte[] buffer;
        http.onReceive = (ubyte[] data) { buffer ~= data; return data.length; };
        http.perform();

        return Response(cast(int) http.statusLine.code, cast(string) buffer.idup);
    }
    catch (CurlException e)
        throw new UniRateException("Network error: " ~ e.msg);
}

/// Map an HTTP status code to the appropriate typed exception.
private UniRateException mapStatus(int status, string content)
{
    immutable body_ = content.strip;
    switch (status)
    {
        case 400:
            return new InvalidDateException();
        case 401:
            return new AuthenticationException();
        case 404:
            return new InvalidCurrencyException();
        case 429:
            return new RateLimitException();
        default:
            // 403 (Pro-gate), 503, and everything else carry the status/body.
            return new APIException(status, body_);
    }
}
