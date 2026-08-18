/**
 * Mock (offline) test suite.
 *
 * Every block injects a stub $(D Transport) so no network is touched — these
 * run on a plain `dub test`. The suite covers all nine client methods plus the
 * full HTTP-status error mapping.
 */
module unirate.mock_tests;

version (unittest):

import core.time : seconds;
import std.algorithm.searching : startsWith;
import std.exception : collectException;
import std.string : indexOf, split;
import std.uri : decodeComponent;

import unirate;

/// Records the URL/headers the client produced for the last request.
private struct Recorder
{
    string url;
    string[string] headers;
}

/// A client whose transport always returns `status`/`body_`, recording the request.
private Client stubClient(int status, string body_, Recorder* rec = null)
{
    Response t(string url, string[string] headers)
    {
        if (rec !is null)
        {
            rec.url = url;
            rec.headers = headers.dup;
        }
        return Response(status, body_);
    }

    return new Client("test-key", 30.seconds, "https://mock.local", &t);
}

/// Split the query string of a URL into a decoded key/value map.
private string[string] queryOf(string url)
{
    string[string] q;
    immutable i = url.indexOf('?');
    if (i < 0)
        return q;
    foreach (pair; url[i + 1 .. $].split('&'))
    {
        immutable eq = pair.indexOf('=');
        if (eq < 0)
            continue;
        q[decodeComponent(pair[0 .. eq])] = decodeComponent(pair[eq + 1 .. $]);
    }
    return q;
}

// ---- current rates ---------------------------------------------------------

unittest // getRate: parses a string rate, uppercases codes, sends headers
{
    Recorder rec;
    auto client = stubClient(200, `{"rate": "0.9321"}`, &rec);
    immutable rate = client.getRate("usd", "eur");
    assert(rate > 0.9320 && rate < 0.9322, "rate parse");

    auto q = queryOf(rec.url);
    assert(rec.url.indexOf("/api/rates") >= 0, "path");
    assert(q["from"] == "USD" && q["to"] == "EUR", "uppercased codes");
    assert(q["api_key"] == "test-key", "api_key");
    assert(rec.headers["Accept"] == "application/json", "Accept header");
    assert(rec.headers["User-Agent"].startsWith("unirate-d/"), "User-Agent header");
}

unittest // getAllRates: accepts both string and numeric rate values
{
    auto client = stubClient(200, `{"rates": {"EUR": "0.9", "GBP": 0.8}}`);
    auto rates = client.getAllRates("USD");
    assert(rates["EUR"] == 0.9);
    assert(rates["GBP"] == 0.8);
}

unittest // convert: amount lands in the query, result is parsed
{
    Recorder rec;
    auto client = stubClient(200, `{"result": "93.21"}`, &rec);
    immutable v = client.convert(100, "USD", "EUR");
    assert(v > 93.20 && v < 93.22);
    assert(queryOf(rec.url)["amount"] == "100", "integer amount rendered without .0");
}

unittest // convert: fractional amount keeps its decimals
{
    Recorder rec;
    auto client = stubClient(200, `{"result": "1.0"}`, &rec);
    client.convert(2.5, "USD", "EUR");
    assert(queryOf(rec.url)["amount"] == "2.5");
}

unittest // getSupportedCurrencies: decodes the array
{
    auto client = stubClient(200, `{"currencies": ["USD", "EUR", "GBP", "BTC"]}`);
    auto codes = client.getSupportedCurrencies();
    assert(codes.length == 4);
    assert(codes[0] == "USD");
}

// ---- historical (Pro-gated) ------------------------------------------------

unittest // getHistoricalRate: date + amount=1 in query
{
    Recorder rec;
    auto client = stubClient(200, `{"rate": "0.8412"}`, &rec);
    immutable rate = client.getHistoricalRate("2024-01-01", "USD", "EUR");
    assert(rate > 0.841 && rate < 0.842);
    auto q = queryOf(rec.url);
    assert(q["date"] == "2024-01-01");
    assert(q["amount"] == "1");
}

unittest // getHistoricalRates: base rates map
{
    auto client = stubClient(200, `{"rates": {"EUR": "0.84", "GBP": "0.77"}}`);
    auto rates = client.getHistoricalRates("2024-01-01", "USD");
    assert(rates["EUR"] == 0.84 && rates["GBP"] == 0.77);
}

unittest // convertHistorical: result parsed
{
    auto client = stubClient(200, `{"result": "84.12"}`);
    immutable v = client.convertHistorical(100, "USD", "EUR", "2024-01-01");
    assert(v > 84.11 && v < 84.13);
}

unittest // getTimeSeries: joins currencies, decodes nested data
{
    Recorder rec;
    auto client = stubClient(200, `{
        "amount": 1, "base": "USD",
        "start_date": "2024-01-01", "end_date": "2024-01-02",
        "total_days": 2, "currencies": ["EUR","GBP"],
        "data": {"2024-01-01": {"EUR": 0.90, "GBP": 0.79},
                 "2024-01-02": {"EUR": 0.91, "GBP": 0.80}}
    }`, &rec);
    auto ts = client.getTimeSeries("2024-01-01", "2024-01-02", 1, "USD", ["eur", "gbp"]);
    assert(queryOf(rec.url)["currencies"] == "EUR,GBP", "joined + uppercased");
    assert(ts.data["2024-01-01"]["EUR"] == 0.90);
    assert(ts.data["2024-01-02"]["GBP"] == 0.80);
    assert(ts.totalDays == 2);
}

unittest // getHistoricalLimits: totals + per-currency coverage
{
    auto client = stubClient(200, `{
        "total_currencies": 2,
        "currencies": {
            "USD": {"earliest_date": "1999-01-01", "latest_date": "2026-04-20"},
            "EUR": {"earliest_date": "1999-01-01", "latest_date": "2026-04-20"}
        }
    }`);
    auto limits = client.getHistoricalLimits();
    assert(limits.totalCurrencies == 2);
    assert(limits.currencies["USD"].earliestDate == "1999-01-01");
}

// ---- VAT -------------------------------------------------------------------

unittest // getVatRate: single country
{
    Recorder rec;
    auto client = stubClient(200,
        `{"country": "DE", "vat_data": {"country_code": "DE", "country_name": "Germany", "vat_rate": 19.0}}`,
        &rec);
    auto resp = client.getVatRate("de");
    assert(queryOf(rec.url)["country"] == "DE");
    assert(resp.country == "DE");
    assert(resp.vatData.countryName == "Germany");
    assert(resp.vatData.vatRate == 19.0);
}

unittest // getVatRates: all countries
{
    auto client = stubClient(200, `{
        "date": "2026-01-22", "total_countries": 2,
        "vat_rates": {
            "DE": {"country_code": "DE", "country_name": "Germany", "vat_rate": 19.0},
            "FR": {"country_code": "FR", "country_name": "France",  "vat_rate": 20.0}
        }
    }`);
    auto resp = client.getVatRates();
    assert(resp.totalCountries == 2);
    assert(resp.date == "2026-01-22");
    assert(resp.vatRates["FR"].countryName == "France");
}

// ---- error mapping ---------------------------------------------------------

unittest // 403 Pro-gate → APIException carrying the status
{
    auto client = stubClient(403, `{"error": "Historical data access requires a Pro subscription"}`);
    auto e = collectException!APIException(client.getHistoricalRate("2024-01-01", "USD", "EUR"));
    assert(e !is null, "expected APIException");
    assert(e.statusCode == 403);
    assert(e.responseBody.length > 0);
}

unittest // 401 → AuthenticationException
{
    auto client = stubClient(401, "");
    auto e = collectException!AuthenticationException(client.getRate("USD", "EUR"));
    assert(e !is null);
}

unittest // 429 → RateLimitException
{
    auto client = stubClient(429, "");
    auto e = collectException!RateLimitException(client.getRate("USD", "EUR"));
    assert(e !is null);
}

unittest // 404 → InvalidCurrencyException
{
    auto client = stubClient(404, "");
    auto e = collectException!InvalidCurrencyException(client.getRate("USD", "ZZZ"));
    assert(e !is null);
}

unittest // 400 → InvalidDateException
{
    auto client = stubClient(400, "");
    auto e = collectException!InvalidDateException(
        client.getHistoricalRate("not-a-date", "USD", "EUR"));
    assert(e !is null);
}

unittest // 503 → APIException, and it derives from UniRateException
{
    auto client = stubClient(503, "down for maintenance");
    auto e = collectException!UniRateException(client.getRate("USD", "EUR"));
    assert(e !is null);
    auto api = cast(APIException) e;
    assert(api !is null && api.statusCode == 503);
}
