
This smart contract provides a secure escrow mechanism for e-commerce transactions where payment is held in escrow until delivery confirmation. Buyers deposit funds when placing orders, sellers can only withdraw after successful delivery verification, and dispute resolution mechanisms protect both parties.

## Core Features

### Order Management
- Create orders with specified amounts and delivery addresses
- Track order status through lifecycle stages
- Automatic fund locking upon order creation
- Unique order identification system

### Escrow System
- Secure fund holding between buyer and seller
- Automated release upon delivery confirmation
- Refund mechanism for cancelled or disputed orders
- Balance tracking for all participants

### Delivery Verification
- Multi-party confirmation system
- Delivery agent assignment and tracking
- Proof of delivery recording
- Timestamp-based delivery validation

### Dispute Resolution
- Buyer and seller dispute initiation
- Admin-managed dispute resolution
- Evidence submission and tracking
- Fair refund or release decisions

### Security Features
- Role-based access control
- Order state validation
- Timeout mechanisms for stalled orders
- Emergency pause functionality

## Contract Functions

### Public Functions

#### Order Creation
- `create-order`: Buyer creates new order with payment
- `confirm-delivery`: Delivery agent confirms successful delivery
- `release-payment`: Release escrowed funds to seller
- `cancel-order`: Cancel order before shipment
- `request-refund`: Buyer requests refund for issues

#### Dispute Management
- `open-dispute`: Open dispute on problematic order
- `resolve-dispute`: Admin resolves open disputes
- `submit-evidence`: Parties submit supporting evidence

#### Administrative
- `set-admin`: Update contract administrator
- `set-delivery-agent`: Assign delivery verification agent
- `pause-contract`: Emergency pause mechanism
- `resume-contract`: Resume normal operations

### Read-Only Functions

- `get-order`: Retrieve order details by ID
- `get-order-status`: Check current order status
- `get-escrow-balance`: View escrowed amount for order
- `get-total-orders`: Count of all orders
- `is-delivery-agent`: Check if address is authorized agent
- `get-contract-balance`: View total contract holdings

## Order Lifecycle

1. **Created**: Buyer places order, funds locked in escrow
2. **Paid**: Payment confirmed and held
3. **Shipped**: Seller marks order as shipped
4. **In-Transit**: Order with delivery agent
5. **Delivered**: Delivery confirmed by agent
6. **Completed**: Payment released to seller
7. **Cancelled**: Order cancelled, refund processed
8. **Disputed**: Under dispute resolution

## Data Structures

### Order Record
- Order ID (uint)
- Buyer address (principal)
- Seller address (principal)
- Amount (uint)
- Status (string-ascii)
- Delivery address (string-utf8)
- Creation timestamp (uint)
- Delivery timestamp (optional uint)
- Dispute status (bool)

### Escrow Record
- Order ID (uint)
- Held amount (uint)
- Lock status (bool)
- Release timestamp (optional uint)

## Security Considerations

- Only authorized parties can modify orders
- Funds cannot be released without delivery confirmation
- Disputes prevent automatic payment release
- Admin powers limited to dispute resolution
- Time-based safeguards for abandoned orders

## Usage Example

```clarity
;; Buyer creates order
(contract-call? .delivery-escrow create-order seller-address u1000000 u"123 Main St")

;; Seller marks as shipped
(contract-call? .delivery-escrow mark-shipped order-id)

;; Delivery agent confirms delivery
(contract-call? .delivery-escrow confirm-delivery order-id)

;; Payment automatically released to seller
(contract-call? .delivery-escrow release-payment order-id)
```

## Testing

Run contract validation:
```bash
clarinet check
```

## Configuration

Contract settings are defined in `Clarinet.toml`. Deployment configurations for different networks are in the `settings/` directory.

## License

This contract is provided as-is for e-commerce escrow purposes.
