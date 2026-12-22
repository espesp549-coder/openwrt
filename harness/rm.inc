static inline uint16_t *rmnet_map_get_checksum_field(unsigned char protocol,
						 const void *txporthdr)
{
	uint16_t *check = 0;
	switch (protocol) {
	case IPPROTO_TCP:
		check = &(((struct tcphdr *)txporthdr)->check);
		break;

	case IPPROTO_UDP:
		check = &(((struct udphdr *)txporthdr)->check);
		break;

	default:
		check = 0;
		break;
	}

	return check;
}
static inline uint16_t rmnet_map_add_checksums(uint16_t val1, uint16_t val2)
{
	int sum = val1+val2;
	sum = (((sum&0xFFFF0000)>>16) + sum) & 0x0000FFFF;
	return (uint16_t) (sum&0x0000FFFF);
}
static inline uint16_t rmnet_map_subtract_checksums(uint16_t val1,
	uint16_t val2)
{
	return rmnet_map_add_checksums(val1, ~val2);
}
static int rmnet_map_validate_ipv4_packet_checksum(unsigned char *map_payload,
	struct rmnet_map_dl_checksum_trailer_s *cksum_trailer)
{
	struct iphdr *ip4h;
	uint16_t *checksum_field;
	void *txporthdr;
	uint16_t pseudo_checksum;
	uint16_t ip_hdr_checksum;
	uint16_t checksum_value;
	uint16_t ip_payload_checksum;
	uint16_t ip_pseudo_payload_checksum;
	uint16_t checksum_value_final;

	ip4h = (struct iphdr *) map_payload;
	if ((ntohs(ip4h->frag_off) & IP_MF)
		|| ((ntohs(ip4h->frag_off) & IP_OFFSET) > 0))
		return RMNET_MAP_CHECKSUM_FRAGMENTED_PACKET;

	txporthdr = map_payload + ip4h->ihl*4;

	checksum_field = rmnet_map_get_checksum_field(ip4h->protocol,
		txporthdr);

	if (unlikely(!checksum_field))
		return RMNET_MAP_CHECKSUM_ERR_UNKNOWN_TRANSPORT;

	/* RFC 768 - Skip IPv4 UDP packets where sender checksum field is 0 */
	if ((*checksum_field == 0) && (ip4h->protocol == IPPROTO_UDP))
		return RMNET_MAP_CHECKSUM_SKIPPED;

	checksum_value = ~ntohs(cksum_trailer->checksum_value);
	ip_hdr_checksum = ~ip_fast_csum(ip4h, (int)ip4h->ihl);
	ip_payload_checksum = rmnet_map_subtract_checksums(checksum_value,
		ip_hdr_checksum);

	pseudo_checksum = ~ntohs(csum_tcpudp_magic(ip4h->saddr, ip4h->daddr,
		(uint16_t)(ntohs(ip4h->tot_len) - ip4h->ihl*4),
		(uint16_t)ip4h->protocol, 0));
	ip_pseudo_payload_checksum = rmnet_map_add_checksums(
		ip_payload_checksum, pseudo_checksum);

	checksum_value_final = ~rmnet_map_subtract_checksums(
		ip_pseudo_payload_checksum, ntohs(*checksum_field));

	if (unlikely(checksum_value_final == 0)) {
		switch (ip4h->protocol) {
		case IPPROTO_UDP:
			/* RFC 768 */
			LOGD("DL4 1's complement rule for UDP checksum 0");
			checksum_value_final = ~checksum_value_final;
			break;

		case IPPROTO_TCP:
			if (*checksum_field == 0xFFFF) {
				LOGD(
				"DL4 Non-RFC compliant TCP checksum found");
				checksum_value_final = ~checksum_value_final;
			}
			break;
		}
	}

	LOGD(
	"DL4 cksum: ~HW: %04X, field: %04X, pseudo header: %04X, final: %04X",
	~ntohs(cksum_trailer->checksum_value), ntohs(*checksum_field),
	pseudo_checksum, checksum_value_final);

	if (checksum_value_final == ntohs(*checksum_field))
		return RMNET_MAP_CHECKSUM_OK;
	else
		return RMNET_MAP_CHECKSUM_VALIDATION_FAILED;
}
