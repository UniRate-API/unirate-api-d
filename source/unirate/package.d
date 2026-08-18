/**
 * Official D client for the [UniRate API](https://unirateapi.com) — free
 * currency exchange rates, historical data, and VAT rates.
 *
 * Import the package and use the $(D Client) class:
 *
 * ---
 * import unirate;
 * import std.process : environment;
 *
 * auto client = new Client(environment["UNIRATE_API_KEY"]);
 * double rate = client.getRate("USD", "EUR");
 * ---
 *
 * The client depends only on the D standard library.
 */
module unirate;

public import unirate.client;
public import unirate.errors;
public import unirate.models;
