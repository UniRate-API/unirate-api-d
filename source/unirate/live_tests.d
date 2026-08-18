/**
 * Live integration tests — hit api.unirateapi.com.
 *
 * These run as part of `dub test` but self-skip when $(D UNIRATE_API_KEY) is
 * not set, so the default (and offline) test run touches no network. Only
 * free-tier endpoints (rates, convert, currencies, VAT) are exercised;
 * historical/timeseries are Pro-gated and would 403 on a free-tier key.
 *
 *   UNIRATE_API_KEY=your-key dub test
 */
module unirate.live_tests;

version (unittest):

import core.time : seconds;
import std.process : environment;

import unirate;

/// A client from the env key, or null when no key is configured (→ skip).
private Client liveClient()
{
    auto key = environment.get("UNIRATE_API_KEY", "");
    if (key.length == 0)
        return null;
    return new Client(key, 20.seconds);
}

unittest // live: getRate is a plausible USD→EUR value
{
    auto c = liveClient();
    if (c is null)
        return;
    immutable rate = c.getRate("USD", "EUR");
    assert(rate > 0 && rate < 10, "rate out of plausible range");
}

unittest // live: getAllRates includes EUR and returns many rates
{
    auto c = liveClient();
    if (c is null)
        return;
    auto rates = c.getAllRates("USD");
    assert("EUR" in rates, "expected EUR in all rates");
    assert(rates.length >= 100, "expected 100+ rates");
}

unittest // live: convert 100 USD→EUR is plausible
{
    auto c = liveClient();
    if (c is null)
        return;
    immutable result = c.convert(100, "USD", "EUR");
    assert(result > 0 && result < 1000, "result out of plausible range");
}

unittest // live: supported currencies include USD and EUR
{
    auto c = liveClient();
    if (c is null)
        return;
    auto codes = c.getSupportedCurrencies();
    bool usd, eur;
    foreach (code; codes)
    {
        if (code == "USD")
            usd = true;
        if (code == "EUR")
            eur = true;
    }
    assert(usd && eur, "expected USD and EUR among supported currencies");
}

unittest // live: VAT for a single country (DE)
{
    auto c = liveClient();
    if (c is null)
        return;
    auto resp = c.getVatRate("DE");
    assert(resp.vatData.countryCode == "DE");
    assert(resp.vatData.countryName == "Germany");
    assert(resp.vatData.vatRate == 19.0);
}

unittest // live: VAT for all countries
{
    auto c = liveClient();
    if (c is null)
        return;
    auto resp = c.getVatRates();
    assert(resp.totalCountries >= 20, "expected 20+ countries");
    assert(resp.vatRates["DE"].countryName == "Germany");
}
