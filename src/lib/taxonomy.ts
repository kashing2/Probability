/**
 * KODE Scout's industry vocabulary. Each entry links everyday words in English, Bahasa Melayu and Chinese
 * to categories used by the open business dataset, and records which digital services usually fit.
 */
export type ServiceId = 'website' | 'app' | 'system' | 'dashboard' | 'ai' | 'ecommerce' | 'booking' | 'custom' | 'design';

export interface Industry {
  id: string;
  label: { en: string; zh: string; ms: string };
  /** Dataset categories (Overture taxonomy "primary"). */
  categories: string[];
  /** Search words. Longest match wins. English and Malay words are matched on word boundaries. */
  words: string[];
  /** Matches on the business name, for trades the dataset files under a generic category. */
  namePattern?: string;
  /** Do customers of this trade normally need to book a time, table or visit? */
  booking: boolean;
  /** Does this trade normally sell goods that suit an online store? */
  retail: boolean;
  services: ServiceId[];
}

const i = (
  id: string,
  en: string,
  zh: string,
  ms: string,
  categories: string,
  words: string,
  o: { booking?: boolean; retail?: boolean; services: ServiceId[]; name?: string }
): Industry => ({
  id,
  label: { en, zh, ms },
  categories: categories.split(' '),
  words: words.split('|').map((w) => w.trim()),
  namePattern: o.name,
  booking: !!o.booking,
  retail: !!o.retail,
  services: o.services
});

export const INDUSTRIES: Industry[] = [
  i('dental', 'Dental clinics', '牙科诊所', 'Klinik pergigian', 'dental_clinic general_dentistry cosmetic_dentistry orthodontics teeth_whitening',
    'dental clinic|dental clinics|dentist|dentists|dental|orthodontist|klinik gigi|klinik pergigian|pergigian|doktor gigi|牙科诊所|牙科|牙医|牙医诊所|牙齿诊所',
    { booking: true, services: ['website', 'booking', 'ai'], name: 'dental|pergigian|klinik gigi|牙' }),
  i('clinic', 'Clinics & medical', '诊所与医疗', 'Klinik & perubatan',
    'health_care doctors_office family_practice outpatient_care_facility pediatric_clinic dermatology obstetrics_and_gynecology vision_or_eye_care_clinic physical_therapy chiropractic acupuncture naturopathic_medicine fertility_clinic plastic_and_reconstructive_surgery medical_spa dialysis_clinic reproductive_perinatal_and_womens_care',
    'clinic|clinics|medical clinic|doctor|doctors|physiotherapy|physiotherapist|chiropractor|tcm|klinik|klinik swasta|fisioterapi|诊所|医疗|医生|物理治疗|中医|中医诊所',
    { booking: true, services: ['website', 'booking', 'system'] }),
  i('veterinary', 'Vets & pet care', '兽医与宠物', 'Veterinar & haiwan',
    'veterinarian animal_or_pet_service pet_groomer pet_boarding pet_sitting pet_store dog_trainer',
    'vet|vets|veterinarian|veterinary|pet grooming|pet groomer|pet shop|pet shops|pet store|klinik haiwan|kedai haiwan|宠物店|宠物美容|宠物|兽医',
    { booking: true, retail: true, services: ['website', 'booking', 'ecommerce'] }),
  i('restaurant', 'Restaurants', '餐厅', 'Restoran',
    'restaurant chinese_restaurant malaysian_restaurant asian_restaurant seafood_restaurant thai_restaurant indian_restaurant burger_restaurant breakfast_and_brunch_restaurant chicken_restaurant japanese_restaurant ramen_restaurant pizza_restaurant indonesian_restaurant halal_restaurant korean_restaurant vegetarian_restaurant barbecue_restaurant theme_restaurant sushi_restaurant dim_sum_restaurant soup_restaurant steakhouse middle_eastern_restaurant italian_restaurant american_restaurant bar_and_grill_restaurant diner fast_food_restaurant sandwich_shop',
    'restaurant|restaurants|eatery|eateries|dining|restoran|kedai makan|餐厅|餐馆|饭店|酒楼|餐饮',
    { booking: true, services: ['website', 'booking', 'system'] }),
  i('cafe', 'Cafés & bakeries', '咖啡馆与烘焙', 'Kafe & bakeri',
    'cafe coffee_shop bakery dessert_shop tea_room bubble_tea_shop ice_cream_shop smoothie_juice_bar cafeteria',
    'cafe|cafes|café|cafés|coffee shop|coffee shops|bakery|bakeries|dessert shop|bubble tea|kafe|kedai kopi|kedai kek|bakeri|咖啡馆|咖啡店|咖啡厅|面包店|蛋糕店|甜品店|茶室|奶茶店',
    { retail: true, services: ['website', 'ecommerce', 'design'] }),
  i('catering', 'Catering & food service', '餐饮外烩', 'Katering',
    'caterer food_delivery_service food_service food_truck_stand food_beverage_distributor',
    'caterer|caterers|catering|food delivery|katering|外烩|到会|餐饮服务',
    { booking: true, services: ['website', 'system', 'ecommerce'], name: 'catering|katering|canopy|外烩' }),
  i('renovation', 'Renovation & contractors', '装修与承包商', 'Ubah suai & kontraktor',
    'contractor building_or_construction_service home_service housing_or_property_service',
    'renovation|renovation company|renovation companies|renovator|contractor|contractors|construction company|construction companies|construction|builder|builders|ubah suai|ubahsuai|pengubahsuaian|kontraktor|pembinaan|装修|装修公司|翻新|承包商|建筑公司|工程公司',
    { services: ['website', 'system', 'ai'], name: 'renovat|contractor|ubah ?suai|kontraktor|construction|pembinaan|装修|裝修' }),
  i('interior', 'Interior design', '室内设计', 'Reka bentuk dalaman', 'interior_design',
    'interior design|interior designer|interior designers|interior design firm|reka bentuk dalaman|hiasan dalaman|室内设计|室內設計',
    { booking: true, services: ['website', 'design', 'system'], name: 'interior|kitchen cabinet|室内设计|室內設計' }),
  i('homeservices', 'Home & trade services', '家居维修服务', 'Servis rumah',
    'hvac_service laundromat b2b_water_treatment_service landscaping plumbing electrician pest_control_service locksmith cleaning_service septic_service',
    'aircon|air conditioning|aircon service|plumber|plumbers|electrician|electricians|cleaning service|cleaning services|cleaning company|pest control|laundry|laundromat|locksmith|landscaping|servis aircond|tukang paip|pendawaian|dobi|pembersihan|冷气|冷气维修|水电|水管|清洁公司|清洁服务|洗衣店|除虫',
    { booking: true, services: ['website', 'booking', 'app'], name: 'aircon|air ?cond|plumb|electric|cleaning|laundry|dobi|pest|冷气|水电|清洁' }),
  i('beauty', 'Beauty & hair salons', '美容美发', 'Salon & kecantikan',
    'beauty_salon hair_salon barber nail_salon skin_care_and_makeup makeup_artist hair_removal laser_hair_removal waxing hair_replacement personal_or_beauty_service tattoo_and_piercing beauty_service',
    'beauty salon|beauty salons|hair salon|hair salons|salon|salons|barber|barbers|barbershop|barbershops|nail salon|nail salons|beautician|beauty|facial|salon kecantikan|salon rambut|kedai gunting|gunting rambut|美容院|美容|美发|发廊|理发店|美甲|美甲店',
    { booking: true, services: ['booking', 'website', 'app'] }),
  i('spa', 'Spas & massage', '水疗与按摩', 'Spa & urutan', 'spa massage_therapy health_spa day_spa reflexology aromatherapy sauna',
    'spa|spas|massage|massage centre|reflexology|urutan|rumah urut|refleksologi|水疗|按摩|推拿|脚底按摩',
    { booking: true, services: ['booking', 'website'] }),
  i('fitness', 'Gyms & sports', '健身与运动', 'Gim & sukan',
    'gym yoga_studio pilates_studio martial_arts_club dance_studio fitness_trainer badminton_court boxing_class rock_climbing_spot swimming_instructor sport_or_fitness_facility golf_course tennis_court gymnastics_center',
    'gym|gyms|fitness|fitness centre|fitness center|yoga|yoga studio|pilates|martial arts|dance studio|badminton court|futsal|gim|gimnasium|pusat kecergasan|gelanggang|健身房|健身|健身中心|瑜伽|舞蹈|武术|羽毛球馆',
    { booking: true, services: ['booking', 'app', 'system'] }),
  i('education', 'Tuition & training', '补习与培训', 'Tuisyen & latihan',
    'tutoring_service language_school music_school art_school driving_school specialty_school computer_coaching cooking_school test_preparation vocational_and_technical_school educational_service',
    'tuition centre|tuition center|tuition centres|tuition|tutor|tutors|tutoring|learning centre|training centre|music school|driving school|language school|pusat tuisyen|tuisyen|pusat latihan|sekolah memandu|kelas muzik|补习中心|补习班|补习|培训中心|培训|音乐学校|驾驶学院|语言中心',
    { booking: true, services: ['website', 'system', 'app'], name: 'tuisyen|tuition|补习' }),
  i('childcare', 'Preschools & childcare', '幼儿园与托儿', 'Tadika & taska', 'preschool day_care_preschool',
    'preschool|preschools|kindergarten|kindergartens|childcare|child care|daycare|nursery|tadika|taska|prasekolah|幼儿园|幼稚园|托儿所|安亲班',
    { booking: true, services: ['website', 'system', 'app'], name: 'tadika|taska|kindergarten|幼儿园|幼稚园' }),
  i('hotel', 'Hotels & homestays', '酒店与民宿', 'Hotel & homestay',
    'hotel lodging lodge holiday_rental_home resort hostel bed_and_breakfast service_apartment cottage motel inn cabin beach_resort guest_house campground',
    'hotel|hotels|homestay|homestays|resort|resorts|guesthouse|hostel|chalet|budget hotel|boutique hotel|rumah tumpangan|penginapan|inap desa|酒店|民宿|旅馆|度假村|客栈',
    { booking: true, services: ['booking', 'website', 'system'] }),
  i('travel', 'Travel & tours', '旅游', 'Pelancongan', 'travel_service tour_operator travel_agent sightseeing_tour_agency boat_tour car_rental_service scuba_diving_center passport_and_visa_service limo_service',
    'travel agency|travel agencies|travel agent|tour operator|tour operators|car rental|car rentals|umrah agency|agensi pelancongan|agensi umrah|sewa kereta|旅行社|旅游公司|租车|租车公司',
    { booking: true, services: ['booking', 'website', 'app'] }),
  i('automotive', 'Car workshops', '汽车维修', 'Bengkel kereta',
    'automotive_repair auto_detailing automotive_service car_wash tire_dealer_and_repair motorcycle_repair car_window_tinting auto_glass_service auto_customization auto_body_shop towing_service oil_change_station tire_shop truck_repair auto_restoration_service',
    'car workshop|car workshops|workshop|workshops|auto repair|mechanic|mechanics|car wash|car detailing|tyre shop|tyre shops|motorcycle workshop|bengkel|bengkel kereta|bengkel motor|kedai tayar|cuci kereta|汽车维修|修车厂|车厂|修车|洗车|轮胎店|汽车美容',
    { booking: true, services: ['booking', 'website', 'system'] }),
  i('cardealer', 'Car & motorcycle dealers', '车行', 'Pengedar kenderaan', 'auto_dealer motorcycle_dealer auto_parts_store auto_company bike_store',
    'car dealer|car dealers|used car|used cars|used car dealer|motorcycle dealer|motorcycle shop|auto parts|kereta terpakai|pengedar kereta|kedai motor|alat ganti|车行|二手车|二手车行|摩托店|汽车零件',
    { booking: true, retail: true, services: ['website', 'system', 'ecommerce'] }),
  i('realestate', 'Property agencies', '房地产', 'Hartanah', 'real_estate_service real_estate_agent home_developer property_management apartment_agent',
    'real estate|real estate agency|real estate agencies|property agency|property agencies|property agent|property agents|property developer|property developers|ejen hartanah|hartanah|pemaju|pemaju hartanah|房地产|房产中介|地产中介|发展商|房地产公司',
    { booking: true, services: ['website', 'system', 'ai'] }),
  i('legal', 'Law firms', '律师事务所', 'Firma guaman', 'attorney_or_law_firm notary_public',
    'law firm|law firms|lawyer|lawyers|legal firm|peguam|firma guaman|律师楼|律师事务所|律师|律师行',
    { booking: true, services: ['website', 'system', 'ai'] }),
  i('finance', 'Accounting & financial', '会计与金融', 'Perakaunan & kewangan', 'accountant financial_service financial_advising insurance_agency tax_service installment_loans',
    'accountant|accountants|accounting firm|accounting firms|audit firm|bookkeeping|insurance agency|insurance agent|financial adviser|akauntan|perakaunan|firma audit|insurans|会计师|会计事务所|会计公司|会计|保险代理|财务顾问',
    { services: ['website', 'system', 'ai'] }),
  i('events', 'Events & weddings', '活动与婚礼', 'Acara & perkahwinan', 'party_and_event_planning wedding_planning event_photography_service bridal_shop event_venue party_supply_store photographer',
    'event planner|event planners|event company|event companies|event management|wedding planner|wedding planners|bridal|photographer|photographers|photography studio|perancang majlis|perancang perkahwinan|butik pengantin|jurugambar|婚礼策划|婚庆|婚纱店|活动公司|活动策划|摄影师|摄影工作室',
    { booking: true, services: ['website', 'booking', 'design'] }),
  i('fashion', 'Fashion & accessories', '服装与配饰', 'Fesyen & aksesori',
    'clothing_store womens_clothing_store fashion_boutique shoe_store jewelry_store fashion_accessories_store fashion_and_apparel_store childrens_clothing_store mens_clothing_store eyewear_store watch_store tailor',
    'boutique|boutiques|clothing store|clothing stores|clothing shop|fashion|fashion store|shoe shop|jewellery shop|jewelry store|jeweller|optical shop|tailor|butik|kedai baju|kedai pakaian|kedai kasut|kedai emas|kedai cermin mata|tukang jahit|服装店|时装店|精品店|鞋店|珠宝店|金店|眼镜店|裁缝',
    { retail: true, services: ['ecommerce', 'website', 'design'] }),
  i('furniture', 'Furniture & home', '家具与家居', 'Perabot & hiasan', 'furniture_store home_goods_store home_improvement_store hardware_home_and_garden_store kitchen_supply_store lighting_store mattress_store carpet_store appliance_store',
    'furniture|furniture store|furniture stores|furniture shop|furniture shops|curtain shop|lighting shop|home decor|perabot|kedai perabot|kedai langsir|家具店|家具|家私|窗帘店|灯饰',
    { retail: true, services: ['ecommerce', 'website', 'system'], name: 'furniture|perabot|家具|家私|傢俬' }),
  i('hardware', 'Hardware & building supply', '五金建材', 'Perkakasan & bahan binaan', 'hardware_store building_supply_store tile_store paint_store',
    'hardware store|hardware stores|hardware shop|building materials|building supplier|kedai hardware|perkakasan|bahan binaan|五金店|五金|建材',
    { retail: true, services: ['ecommerce', 'system', 'website'] }),
  i('electronics', 'Phones & electronics', '手机与电子', 'Telefon & elektronik', 'mobile_phone_store electronics_store computer_store it_service_and_computer_repair mobile_phone_repair_service',
    'phone shop|phone shops|mobile phone shop|computer shop|computer shops|electronics store|phone repair|computer repair|kedai telefon|kedai komputer|手机店|电脑店|电子产品|手机维修|电脑维修',
    { retail: true, services: ['ecommerce', 'website', 'system'] }),
  i('grocery', 'Grocery & food retail', '杂货与食品', 'Runcit & makanan', 'grocery_store convenience_store food_and_beverage_store produce_store health_food_store butcher_shop seafood_market specialty_foods_store supermarket',
    'grocery|grocery store|grocery stores|minimart|mini market|supermarket|supermarkets|frozen food|organic shop|kedai runcit|pasar mini|pasar raya|makanan sejuk beku|杂货店|超市|迷你市场|有机店|冷冻食品',
    { retail: true, services: ['ecommerce', 'system', 'app'] }),
  i('pharmacy', 'Pharmacies', '药房', 'Farmasi', 'pharmacy drugstore',
    'pharmacy|pharmacies|chemist|farmasi|药房|药店|药剂行', { retail: true, services: ['ecommerce', 'system', 'website'] }),
  i('gifts', 'Florists, gifts & hobbies', '花店礼品与爱好', 'Kedai bunga & hadiah',
    'flowers_and_gifts_store florist toy_store bookstore arts_crafts_and_hobby_store sporting_goods_store beauty_supply_store nursery_and_gardening_store musical_instrument_store baby_gear_and_furniture_store',
    'florist|florists|flower shop|flower shops|gift shop|gift shops|toy shop|bookstore|bookshop|sports shop|cosmetics shop|kedai bunga|kedai hadiah|kedai buku|kedai mainan|花店|礼品店|玩具店|书店|文具店|化妆品店',
    { retail: true, services: ['ecommerce', 'website', 'design'] }),
  i('printing', 'Printing & signage', '印刷与招牌', 'Percetakan & papan tanda', 'printing_service signage_service advertising_agency',
    'printing|printing shop|printing company|printing companies|signage|signboard|advertising agency|percetakan|kedai cetak|papan tanda|印刷公司|印刷|印刷厂|招牌|广告公司',
    { retail: true, services: ['ecommerce', 'system', 'website'] }),
  i('manufacturing', 'Manufacturers & industrial', '制造与工业', 'Pengilang & industri', 'manufacturer industrial_equipment_manufacturer commercial_industrial engineering_service metal_fabricator machine_shop industrial_equipment wholesale_store b2b_manufacturing_and_industrial_supplier',
    'manufacturer|manufacturers|factory|factories|engineering company|engineering companies|industrial supplier|wholesaler|wholesalers|pengilang|kilang|kejuruteraan|pemborong|制造商|工厂|厂商|工程|批发商|批发',
    { services: ['website', 'system', 'dashboard'] }),
  i('logistics', 'Logistics & moving', '物流与搬运', 'Logistik & pemindahan', 'freight_and_cargo_service mover courier_and_delivery_service storage_facility shipping_center taxi_service',
    'logistics|logistics company|logistics companies|freight|courier|mover|movers|moving company|lorry transport|logistik|syarikat logistik|lori sewa|pindah rumah|物流公司|物流|搬家公司|搬家|货运|罗里',
    { booking: true, services: ['system', 'app', 'website'], name: 'mover|lorry|lori|logisti|搬家|物流' }),
  i('entertainment', 'Leisure & entertainment', '休闲娱乐', 'Hiburan & rekreasi', 'karaoke_venue escape_room indoor_playcenter arcade bowling_alley amusement_park go_kart_club paintball pool_billiards art_gallery bar pub lounge water_park',
    'karaoke|escape room|escape rooms|indoor playground|arcade|bowling|theme park|bar|bars|pub|pubs|pusat hiburan|taman permainan dalaman|卡拉ok|密室逃脱|室内游乐场|游乐园|酒吧|娱乐场所',
    { booking: true, services: ['booking', 'website', 'app'] }),
  i('professional', 'Professional services', '专业服务', 'Perkhidmatan profesional', 'professional_service corporate_or_business_office information_technology_company software_development employment_agency security_service architect business_consultant telecommunications_company',
    'professional services|consultant|consultants|consulting firm|consultancy|architect|architects|recruitment agency|security company|company secretary|perunding|arkitek|syarikat perunding|顾问公司|顾问|建筑师|秘书公司|人力资源公司',
    { services: ['website', 'ai', 'system'] })
];

export const industryById = new Map(INDUSTRIES.map((x) => [x.id, x]));
const byCategory = new Map(INDUSTRIES.flatMap((x) => x.categories.map((c) => [c, x.id] as const)));

/** Category first, then the name for trades filed under something generic. */
export function industryFor(category: string | null | undefined, name = ''): string | null {
  const direct = category ? byCategory.get(category) : undefined;
  const generic = !direct || ['professional', 'homeservices', 'clinic'].includes(direct);
  if (generic) {
    const named = INDUSTRIES.find((x) => x.namePattern && new RegExp(x.namePattern, 'i').test(name));
    if (named) return named.id;
  }
  return direct ?? null;
}

/** Top-level dataset groups that are not sales prospects: parks, worship, government, landmarks. */
export const NON_PROSPECT_TOPS = ['geographic_entities', 'community_and_government', 'cultural_and_historic'];

export const categoryLabel = (c: string | null | undefined) => (c ? c.replace(/_/g, ' ').replace(/^./, (m) => m.toUpperCase()) : 'Uncategorised');

/** Narrower trades inside an industry. "Florists" should not return every gift and hobby shop. */
export interface Trade {
  id: string;
  label: string;
  industry: string;
  words: string[];
  categories: string[];
  /** PostgreSQL regular expression on the name, for trades the dataset has no reliable category for. */
  namePattern?: string;
}
const t = (id: string, label: string, industry: string, words: string, categories = '', namePattern?: string): Trade => ({
  id, label, industry, words: words.split('|'), categories: categories ? categories.split(' ') : [], namePattern
});
export const TRADES: Trade[] = [
  t('florist', 'Florists', 'gifts', 'florist|florists|flower shop|flower shops|kedai bunga|花店', 'florist', 'florist|flower|\\mbunga\\M|花'),
  t('bookshop', 'Bookshops', 'gifts', 'bookstore|bookstores|bookshop|bookshops|kedai buku|书店', 'bookstore'),
  t('toys', 'Toy shops', 'gifts', 'toy shop|toy shops|kedai mainan|玩具店', 'toy_store'),
  t('aircon', 'Air-conditioning services', 'homeservices', 'aircon|air conditioning|aircon service|servis aircond|冷气|冷气维修', 'hvac_service', '\\mair ?-?con|冷气|冷氣'),
  t('plumber', 'Plumbers', 'homeservices', 'plumber|plumbers|tukang paip|水管', 'plumbing', 'plumb|paip'),
  t('electrician', 'Electricians', 'homeservices', 'electrician|electricians|pendawaian', 'electrician', 'elektrik|electrical|wiring'),
  t('cleaning', 'Cleaning companies', 'homeservices', 'cleaning service|cleaning services|cleaning company|cleaning companies|pembersihan|清洁公司|清洁服务', 'cleaning_service', '\\mclean|pembersihan|清洁'),
  t('laundry', 'Laundries', 'homeservices', 'laundry|laundromat|laundromats|dobi|洗衣店', 'laundromat dry_cleaning'),
  t('\\mpest', 'Pest control', 'homeservices', 'pest control|除虫', 'pest_control_service', '\\mpest'),
  t('barber', 'Barbers', 'beauty', 'barber|barbers|barbershop|barbershops|kedai gunting|gunting rambut|理发店', 'barber'),
  t('nails', 'Nail salons', 'beauty', 'nail salon|nail salons|美甲|美甲店', 'nail_salon'),
  t('hair', 'Hair salons', 'beauty', 'hair salon|hair salons|salon rambut|美发|发廊', 'hair_salon'),
  t('bakery', 'Bakeries', 'cafe', 'bakery|bakeries|bakeri|kedai kek|面包店|蛋糕店', 'bakery'),
  t('gym', 'Gyms', 'fitness', 'gym|gyms|gim|gimnasium|健身房', 'gym'),
  t('yoga', 'Yoga and pilates studios', 'fitness', 'yoga|yoga studio|yoga studios|pilates|瑜伽', 'yoga_studio pilates_studio'),
  t('driving', 'Driving schools', 'education', 'driving school|driving schools|sekolah memandu|驾驶学院', 'driving_school'),
  t('music', 'Music schools', 'education', 'music school|music schools|kelas muzik|音乐学校', 'music_school'),
  t('tuition', 'Tuition centres', 'education', 'tuition centre|tuition center|tuition centres|tuition|pusat tuisyen|tuisyen|补习中心|补习班|补习', 'tutoring_service test_preparation', 'tuisyen|tuition|补习'),
  t('homestay', 'Homestays', 'hotel', 'homestay|homestays|inap desa|民宿', 'holiday_rental_home cottage guest_house bed_and_breakfast', 'homestay|民宿'),
  t('resort', 'Resorts and chalets', 'hotel', 'resort|resorts|chalet|度假村', 'resort beach_resort cabin', 'resort|chalet'),
  t('carwash', 'Car washes and detailing', 'automotive', 'car wash|car washes|car detailing|cuci kereta|洗车|汽车美容', 'car_wash auto_detailing'),
  t('tyres', 'Tyre shops', 'automotive', 'tyre shop|tyre shops|kedai tayar|轮胎店', 'tire_dealer_and_repair tire_shop'),
  t('motorbike', 'Motorcycle workshops', 'automotive', 'motorcycle workshop|motorcycle workshops|bengkel motor', 'motorcycle_repair'),
  t('carrental', 'Car rental', 'travel', 'car rental|car rentals|sewa kereta|租车|租车公司', 'car_rental_service'),
  t('umrah', 'Umrah and hajj agencies', 'travel', 'umrah agency|agensi umrah|umrah', '', 'umrah|haji'),
  t('photographer', 'Photographers', 'events', 'photographer|photographers|photography studio|jurugambar|摄影师|摄影工作室', 'event_photography_service photographer'),
  t('wedding', 'Wedding planners and bridal', 'events', 'wedding planner|wedding planners|bridal|perancang perkahwinan|butik pengantin|婚礼策划|婚庆|婚纱店', 'wedding_planning bridal_shop'),
  t('jeweller', 'Jewellers', 'fashion', 'jewellery shop|jewelry store|jeweller|jewellers|kedai emas|珠宝店|金店', 'jewelry_store'),
  t('optical', 'Optical shops', 'fashion', 'optical shop|optical shops|optician|opticians|kedai cermin mata|眼镜店', 'eyewear_store optometry'),
  t('tailor', 'Tailors', 'fashion', 'tailor|tailors|tukang jahit|裁缝', 'tailor sewing_and_alterations', '\\mtailor|jahit'),
  t('phones', 'Phone shops', 'electronics', 'phone shop|phone shops|mobile phone shop|phone repair|kedai telefon|手机店|手机维修', 'mobile_phone_store mobile_phone_repair_service'),
  t('computers', 'Computer shops', 'electronics', 'computer shop|computer shops|computer repair|kedai komputer|电脑店|电脑维修', 'computer_store it_service_and_computer_repair'),
  t('physio', 'Physiotherapists', 'clinic', 'physiotherapy|physiotherapist|physiotherapists|fisioterapi|物理治疗', 'physical_therapy', 'physio|fisio'),
  t('tcm', 'Traditional Chinese medicine', 'clinic', 'tcm|中医|中医诊所', 'acupuncture naturopathic_medicine', 'tcm|中医|中醫|acupuncture'),
  t('vet', 'Veterinary clinics', 'veterinary', 'vet|vets|veterinarian|veterinary|veterinary clinic|klinik haiwan|兽医', 'veterinarian'),
  t('petgroom', 'Pet groomers', 'veterinary', 'pet grooming|pet groomer|pet groomers|宠物美容', 'pet_groomer', '\\mgroom'),
  t('petshop', 'Pet shops', 'veterinary', 'pet shop|pet shops|pet store|kedai haiwan|宠物店', 'pet_store'),
  t('mover', 'Movers', 'logistics', 'mover|movers|moving company|pindah rumah|lori sewa|搬家公司|搬家', 'mover', '\\mmover|\\mlori|lorry|pindah|搬'),
  t('karaoke', 'Karaoke', 'entertainment', 'karaoke|卡拉ok', 'karaoke_venue'),
  t('escape', 'Escape rooms', 'entertainment', 'escape room|escape rooms|密室逃脱', 'escape_room'),
  t('signage', 'Signage makers', 'printing', 'signage|signboard|papan tanda|招牌', 'signage_service', 'sign ?board|signage|signcraft|papan tanda|招牌'),
  t('homedev', 'Property developers', 'realestate', 'property developer|property developers|pemaju|pemaju hartanah|发展商', 'home_developer')
];
export const tradeById = new Map(TRADES.map((x) => [x.id, x]));
