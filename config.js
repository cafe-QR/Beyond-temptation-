/* ============================ SETUP: EDIT THIS BLOCK ============================ */
const SUPABASE_URL      = "YOUR_SUPABASE_URL";       // e.g. https://abcd1234.supabase.co
const SUPABASE_ANON_KEY = "YOUR_SUPABASE_ANON_KEY";  // anon / publishable key. NEVER the service_role / secret key.
const CAFE_INFO = {                                   // sample details: replace with yours
  address: "12, Temple Road, Indiranagar, Bengaluru 560038",
  hours:   "Mon–Fri 8 am – 10 pm · Sat–Sun 8 am – 11 pm",
  phone:   "+91 98765 43210",
  gstin:   "",                                        // printed on bills when filled in
  upi:     "",                                        // your UPI ID, e.g. "cafename@okhdfcbank". Leave empty to hide UPI payment.
  upiName: ""                                         // name shown in the customer's UPI app (blank = cafe name)
};
const DEMO_PIN = "1234";
/* ================================================================================ */
