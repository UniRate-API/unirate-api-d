/**
 * Response value types returned by the UniRate API client.
 *
 * These plain structs mirror the JSON shapes documented by the API. They are
 * decoded from $(D std.json.JSONValue) inside the client; the parsing helpers
 * live here too so the client module stays focused on transport.
 */
module unirate.models;

import std.conv : to;
import std.json : JSONValue, JSONType;

import unirate.errors : UniRateException;

/// VAT information for a single country.
struct VatRate
{
    string countryCode;
    string countryName;
    double vatRate = 0;
}

/// Response of $(D Client.getVatRate) — VAT data for one country.
struct VatCountryResponse
{
    string country;
    VatRate vatData;
}

/// Response of $(D Client.getVatRates) — VAT data for every supported country.
struct VatRatesResponse
{
    string date;
    int totalCountries;
    VatRate[string] vatRates;
}

/// Historical data coverage for a single currency.
struct HistoricalLimit
{
    string earliestDate;
    string latestDate;
    int totalDays;
    string description;
}

/// Response of $(D Client.getHistoricalLimits).
struct HistoricalLimits
{
    int totalCurrencies;
    string dataSource;
    HistoricalLimit[string] currencies;
}

/**
 * Response of $(D Client.getTimeSeries). $(D data) is keyed first by date
 * (YYYY-MM-DD) and then by currency code.
 */
struct TimeSeriesData
{
    double amount = 0;
    string base;
    string startDate;
    string endDate;
    int totalDays;
    string[] currencies;
    double[string][string] data;
}

/**
 * Coerce a JSON scalar to a $(D double).
 *
 * The API returns numeric values inconsistently: rate values come back as
 * JSON strings (e.g. `"0.92"`) in some endpoints and as JSON numbers in
 * others. This normalises both forms.
 */
double asDouble(const JSONValue value)
{
    switch (value.type)
    {
        case JSONType.float_:
            return value.floating;
        case JSONType.integer:
            return cast(double) value.integer;
        case JSONType.uinteger:
            return cast(double) value.uinteger;
        case JSONType.string:
            return value.str.length ? to!double(value.str) : 0.0;
        default:
            throw new UniRateException("Expected a numeric value, got " ~ to!string(value.type));
    }
}

/// Read a string field if present, else "".
package string strOr(const JSONValue obj, string key)
{
    if (auto p = key in obj)
        return p.type == JSONType.string ? p.str : "";
    return "";
}

/// Read an integer field if present, else 0.
package int intOr(const JSONValue obj, string key)
{
    if (auto p = key in obj)
    {
        switch (p.type)
        {
            case JSONType.integer:
                return cast(int) p.integer;
            case JSONType.uinteger:
                return cast(int) p.uinteger;
            case JSONType.float_:
                return cast(int) p.floating;
            default:
                return 0;
        }
    }
    return 0;
}

/// Parse a `{country_code, country_name, vat_rate}` object.
package VatRate parseVatRate(const JSONValue obj)
{
    VatRate r;
    r.countryCode = strOr(obj, "country_code");
    r.countryName = strOr(obj, "country_name");
    if (auto p = "vat_rate" in obj)
        r.vatRate = asDouble(*p);
    return r;
}
