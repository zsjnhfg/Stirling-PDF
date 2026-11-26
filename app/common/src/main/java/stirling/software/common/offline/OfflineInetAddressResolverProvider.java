package stirling.software.common.offline;

import java.net.InetAddress;
import java.net.UnknownHostException;
import java.net.spi.InetAddressResolver;
import java.net.spi.InetAddressResolverProvider;
import java.util.Locale;
import java.util.stream.Stream;

/**
 * Hard offline guard, installed JVM-wide through {@code META-INF/services}.
 *
 * <p>Any attempt to resolve a non-local host name fails with {@link UnknownHostException} and is
 * logged at WARNING level. Because every HTTP client in the JVM (java.net, HttpClient, OkHttp,
 * Apache HttpClient, ...) has to resolve the host name before it can open a socket, this blocks
 * outbound traffic even from code paths that were added upstream after this fork was made.
 *
 * <p>Loopback and the local machine name stay resolvable so that the embedded Jetty server,
 * Spring's local-host detection and internal (localhost) API self-calls keep working.
 *
 * <p>Escape hatch for development only: {@code -Dstirling.offline.disabled=true}.
 */
public final class OfflineInetAddressResolverProvider extends InetAddressResolverProvider {

    private static final System.Logger LOG =
            System.getLogger(OfflineInetAddressResolverProvider.class.getName());

    @Override
    public InetAddressResolver get(Configuration configuration) {
        final InetAddressResolver builtin = configuration.builtinResolver();
        if (Boolean.getBoolean("stirling.offline.disabled")) {
            return builtin;
        }
        return new InetAddressResolver() {
            @Override
            public Stream<InetAddress> lookupByName(String host, LookupPolicy lookupPolicy)
                    throws UnknownHostException {
                if (host == null || host.isEmpty() || isLocalName(host)) {
                    return builtin.lookupByName(host, lookupPolicy);
                }
                LOG.log(
                        System.Logger.Level.WARNING,
                        "OFFLINE MODE: blocked DNS lookup for \"{0}\" (no network access allowed)",
                        host);
                throw new UnknownHostException(
                        "offline build: network access blocked (" + host + ")");
            }

            @Override
            public String lookupByAddress(byte[] addr) throws UnknownHostException {
                return builtin.lookupByAddress(addr);
            }
        };
    }

    @Override
    public String name() {
        return "stirling-offline";
    }

    private static boolean isLocalName(String host) {
        String h = host.toLowerCase(Locale.ROOT);
        if (h.equals("localhost") || h.endsWith(".localhost") || h.equals("::1")) {
            return true;
        }
        String hostName = System.getenv("COMPUTERNAME");
        if (hostName == null || hostName.isEmpty()) {
            hostName = System.getenv("HOSTNAME");
        }
        if (hostName != null && !hostName.isEmpty()) {
            String local = hostName.toLowerCase(Locale.ROOT);
            return h.equals(local) || h.equals(local + ".local") || h.startsWith(local + ".");
        }
        return false;
    }
}
