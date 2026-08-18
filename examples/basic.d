/**
 * Basic runnable example for the UniRate D client.
 *
 * Build & run from the repo root:
 *
 *   UNIRATE_API_KEY=your-key dub run -c example
 *
 * (or compile examples/basic.d against the library directly).
 */
module example.basic;

import std.stdio : writefln, stderr;
import std.process : environment;

import unirate;

int main()
{
    auto key = environment.get("UNIRATE_API_KEY", "");
    if (key.length == 0)
    {
        stderr.writeln("UNIRATE_API_KEY env var is required");
        return 1;
    }

    auto client = new Client(key);

    immutable rate = client.getRate("USD", "EUR");
    writefln("USD -> EUR: %.4f", rate);

    immutable euros = client.convert(100, "USD", "EUR");
    writefln("100 USD = %.2f EUR", euros);

    auto currencies = client.getSupportedCurrencies();
    writefln("%d currencies supported", currencies.length);

    return 0;
}
