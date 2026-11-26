package stirling.software.common.offline;

import java.io.IOException;
import java.net.Proxy;
import java.net.ProxySelector;
import java.net.SocketAddress;
import java.net.URI;
import java.util.List;

/**
 * Second layer of the offline guarantee.
 *
 * <p>Java picks up proxy settings from the environment/system properties; a proxy would be another
 * way out of the box. This selector answers "no proxy" for every request so all clients go direct,
 * where {@link OfflineInetAddressResolverProvider} already refuses to resolve the target host.
 *
 * <p>Call {@link #install()} as the very first statement of {@code main}.
 */
public final class OfflineNetworkGuard {

    private static final System.Logger LOG = System.getLogger(OfflineNetworkGuard.class.getName());

    private OfflineNetworkGuard() {}

    public static void install() {
        if (Boolean.getBoolean("stirling.offline.disabled")) {
            LOG.log(
                    System.Logger.Level.WARNING,
                    "OFFLINE MODE DISABLED by -Dstirling.offline.disabled");
            return;
        }
        ProxySelector.setDefault(new NoProxySelector());
        LOG.log(
                System.Logger.Level.INFO,
                "OFFLINE MODE active: DNS lookups for non-local hosts are refused, proxies disabled");
    }

    private static final class NoProxySelector extends ProxySelector {
        @Override
        public List<Proxy> select(URI uri) {
            return List.of(Proxy.NO_PROXY);
        }

        @Override
        public void connectFailed(URI uri, SocketAddress sa, IOException ioe) {
            // never used: NO_PROXY never fails
        }
    }
}
