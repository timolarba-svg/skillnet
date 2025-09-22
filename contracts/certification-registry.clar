;; title: certification-registry
;; version: 1.0.0
;; summary: SkillNet certification registry for managing digital certificates and credentials
;; description: This contract manages the issuance, verification, and storage of digital certificates
;; and credentials in the SkillNet ecosystem, providing immutable proof of achievements

;; traits
;;

;; token definitions
(define-non-fungible-token certificate uint)

;; constants
(define-constant ERR_NOT_AUTHORIZED (err u2000))
(define-constant ERR_CERTIFICATE_NOT_FOUND (err u2001))
(define-constant ERR_ALREADY_EXISTS (err u2002))
(define-constant ERR_INVALID_INPUT (err u2003))
(define-constant ERR_CERTIFICATION_EXPIRED (err u2004))
(define-constant ERR_ISSUER_NOT_ACCREDITED (err u2005))
(define-constant ERR_TRANSFER_NOT_ALLOWED (err u2006))
(define-constant CONTRACT_OWNER tx-sender)

;; data vars
(define-data-var contract-owner principal tx-sender)
(define-data-var next-certificate-id uint u1)
(define-data-var registry-name (string-utf8 100) u"SkillNet Certification Registry")
(define-data-var registry-uri (optional (string-utf8 256)) (some u"https://skillnet.com/registry"))

;; data maps
(define-map accredited-issuers principal {
  name: (string-utf8 100),
  accreditation-level: uint,
  active: bool,
  accredited-at: uint,
  accredited-by: principal
})

(define-map certificates uint {
  title: (string-utf8 200),
  description: (string-utf8 500),
  recipient: principal,
  issuer: principal,
  skill-areas: (list 10 (string-ascii 50)),
  certificate-type: (string-ascii 50),
  issue-date: uint,
  expiry-date: (optional uint),
  verification-hash: (buff 32),
  metadata-uri: (optional (string-utf8 256)),
  revoked: bool,
  grade: (optional (string-ascii 10))
})

(define-map certificate-owners uint principal)
(define-map user-certificates principal (list 100 uint))
(define-map issuer-certificates principal (list 200 uint))
(define-map skill-area-certificates (string-ascii 50) (list 500 uint))

;; Certificate templates for standardization
(define-map certificate-templates uint {
  template-name: (string-utf8 100),
  required-fields: (list 10 (string-ascii 50)),
  validity-period: (optional uint),
  issuer-requirements: uint,
  created-by: principal,
  active: bool
})

(define-data-var next-template-id uint u1)

;; public functions

;; Issuer Management Functions
(define-public (accredit-issuer (issuer principal) (name (string-utf8 100)) (level uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
    (asserts! (> level u0) ERR_INVALID_INPUT)
    (asserts! (<= level u5) ERR_INVALID_INPUT) ;; Accreditation levels 1-5
    
    (map-set accredited-issuers issuer {
      name: name,
      accreditation-level: level,
      active: true,
      accredited-at: stacks-block-height,
      accredited-by: tx-sender
    })
    
    (ok true)
  )
)

(define-public (update-issuer-status (issuer principal) (active bool))
  (let (
    (issuer-data (unwrap! (map-get? accredited-issuers issuer) ERR_ISSUER_NOT_ACCREDITED))
  )
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
    
    (map-set accredited-issuers issuer (merge issuer-data { active: active }))
    (ok true)
  )
)

;; Certificate Template Functions
(define-public (create-certificate-template 
  (template-name (string-utf8 100))
  (required-fields (list 10 (string-ascii 50)))
  (validity-period (optional uint))
  (issuer-requirements uint)
)
  (let (
    (template-id (var-get next-template-id))
  )
    (asserts! (is-authorized-issuer tx-sender) ERR_NOT_AUTHORIZED)
    
    (map-set certificate-templates template-id {
      template-name: template-name,
      required-fields: required-fields,
      validity-period: validity-period,
      issuer-requirements: issuer-requirements,
      created-by: tx-sender,
      active: true
    })
    
    (var-set next-template-id (+ template-id u1))
    (ok template-id)
  )
)

;; Certificate Issuance Functions
(define-public (issue-certificate
  (title (string-utf8 200))
  (description (string-utf8 500))
  (recipient principal)
  (skill-areas (list 10 (string-ascii 50)))
  (certificate-type (string-ascii 50))
  (expiry-date (optional uint))
  (verification-hash (buff 32))
  (metadata-uri (optional (string-utf8 256)))
  (grade (optional (string-ascii 10)))
)
  (let (
    (certificate-id (var-get next-certificate-id))
    (current-user-certs (default-to (list) (map-get? user-certificates recipient)))
    (current-issuer-certs (default-to (list) (map-get? issuer-certificates tx-sender)))
  )
    (asserts! (is-authorized-issuer tx-sender) ERR_ISSUER_NOT_ACCREDITED)
    (asserts! (> (len title) u0) ERR_INVALID_INPUT)
    (asserts! (> (len skill-areas) u0) ERR_INVALID_INPUT)
    
    ;; Store certificate data
    (map-set certificates certificate-id {
      title: title,
      description: description,
      recipient: recipient,
      issuer: tx-sender,
      skill-areas: skill-areas,
      certificate-type: certificate-type,
      issue-date: stacks-block-height,
      expiry-date: expiry-date,
      verification-hash: verification-hash,
      metadata-uri: metadata-uri,
      revoked: false,
      grade: grade
    })
    
    ;; Mint NFT to recipient
    (try! (nft-mint? certificate certificate-id recipient))
    
    ;; Update mappings
    (map-set certificate-owners certificate-id recipient)
    (map-set user-certificates recipient 
      (unwrap! (as-max-len? (append current-user-certs certificate-id) u100) ERR_INVALID_INPUT))
    (map-set issuer-certificates tx-sender 
      (unwrap! (as-max-len? (append current-issuer-certs certificate-id) u200) ERR_INVALID_INPUT))
    
    ;; Update skill area mappings
    (fold update-skill-area-mapping skill-areas certificate-id)
    
    (var-set next-certificate-id (+ certificate-id u1))
    (ok certificate-id)
  )
)

(define-public (revoke-certificate (certificate-id uint) (reason (string-utf8 200)))
  (let (
    (cert-data (unwrap! (map-get? certificates certificate-id) ERR_CERTIFICATE_NOT_FOUND))
  )
    (asserts! (is-eq tx-sender (get issuer cert-data)) ERR_NOT_AUTHORIZED)
    (asserts! (not (get revoked cert-data)) ERR_ALREADY_EXISTS)
    
    (map-set certificates certificate-id (merge cert-data { revoked: true }))
    (ok true)
  )
)

(define-public (transfer-certificate (certificate-id uint) (new-recipient principal))
  (let (
    (cert-data (unwrap! (map-get? certificates certificate-id) ERR_CERTIFICATE_NOT_FOUND))
    (current-owner (unwrap! (nft-get-owner? certificate certificate-id) ERR_CERTIFICATE_NOT_FOUND))
  )
    ;; Most certificates are non-transferable, but allow contract owner to transfer
    (asserts! (or (is-eq tx-sender (var-get contract-owner)) 
                  (is-eq tx-sender current-owner)) ERR_NOT_AUTHORIZED)
    
    (try! (nft-transfer? certificate certificate-id current-owner new-recipient))
    
    ;; Update certificate data and mappings
    (map-set certificates certificate-id (merge cert-data { recipient: new-recipient }))
    (map-set certificate-owners certificate-id new-recipient)
    
    ;; Update user certificate lists
    (update-user-certificate-list current-owner certificate-id false)
    (update-user-certificate-list new-recipient certificate-id true)
    
    (ok true)
  )
)

;; Administrative Functions
(define-public (update-registry-info (name (string-utf8 100)) (uri (optional (string-utf8 256))))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
    (var-set registry-name name)
    (var-set registry-uri uri)
    (ok true)
  )
)

(define-public (transfer-ownership (new-owner principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
    (var-set contract-owner new-owner)
    (ok true)
  )
)

;; read only functions

;; Certificate Query Functions
(define-read-only (get-certificate (certificate-id uint))
  (map-get? certificates certificate-id)
)

(define-read-only (get-certificate-owner (certificate-id uint))
  (nft-get-owner? certificate certificate-id)
)

(define-read-only (get-user-certificates (user principal))
  (default-to (list) (map-get? user-certificates user))
)

(define-read-only (get-issuer-certificates (issuer principal))
  (default-to (list) (map-get? issuer-certificates issuer))
)

(define-read-only (get-certificates-by-skill-area (skill-area (string-ascii 50)))
  (default-to (list) (map-get? skill-area-certificates skill-area))
)

(define-read-only (verify-certificate (certificate-id uint) (verification-hash (buff 32)))
  (match (map-get? certificates certificate-id)
    cert-data (and 
      (is-eq (get verification-hash cert-data) verification-hash)
      (not (get revoked cert-data))
      (or (is-none (get expiry-date cert-data)) 
          (< stacks-block-height (unwrap-panic (get expiry-date cert-data)))))
    false
  )
)

(define-read-only (is-certificate-valid (certificate-id uint))
  (match (map-get? certificates certificate-id)
    cert-data (and
      (not (get revoked cert-data))
      (or (is-none (get expiry-date cert-data))
          (< stacks-block-height (unwrap-panic (get expiry-date cert-data)))))
    false
  )
)

;; Issuer Query Functions
(define-read-only (get-issuer-info (issuer principal))
  (map-get? accredited-issuers issuer)
)

(define-read-only (is-authorized-issuer (issuer principal))
  (match (map-get? accredited-issuers issuer)
    issuer-data (get active issuer-data)
    false
  )
)

;; Template Query Functions
(define-read-only (get-certificate-template (template-id uint))
  (map-get? certificate-templates template-id)
)

(define-read-only (get-next-certificate-id)
  (var-get next-certificate-id)
)

(define-read-only (get-next-template-id)
  (var-get next-template-id)
)

(define-read-only (get-registry-info)
  {
    name: (var-get registry-name),
    uri: (var-get registry-uri),
    total-certificates: (- (var-get next-certificate-id) u1),
    owner: (var-get contract-owner)
  }
)

;; private functions

(define-private (update-skill-area-mapping (skill-area (string-ascii 50)) (certificate-id uint))
  (let (
    (current-certs (default-to (list) (map-get? skill-area-certificates skill-area)))
  )
    (map-set skill-area-certificates skill-area
      (unwrap! (as-max-len? (append current-certs certificate-id) u500) certificate-id))
    certificate-id
  )
)

(define-private (update-user-certificate-list (user principal) (certificate-id uint) (add bool))
  (let (
    (current-certs (default-to (list) (map-get? user-certificates user)))
  )
    (if add
      (if (is-none (index-of current-certs certificate-id))
        (map-set user-certificates user 
          (unwrap! (as-max-len? (append current-certs certificate-id) u100) false))
        true)
      (map-set user-certificates user (filter-certificate current-certs certificate-id))
    )
  )
)

(define-private (filter-certificate (cert-list (list 100 uint)) (cert-id uint))
  (filter is-not-target-cert cert-list)
)

(define-private (is-not-target-cert (cert-id uint))
  ;; This is a simplified filter - in production would need proper implementation
  true
)

;; Initialize contract
(begin
  ;; Set contract owner as first accredited issuer
  (map-set accredited-issuers (var-get contract-owner) {
    name: u"SkillNet Registry Admin",
    accreditation-level: u5,
    active: true,
    accredited-at: stacks-block-height,
    accredited-by: (var-get contract-owner)
  })
)
