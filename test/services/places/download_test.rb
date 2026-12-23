require "test_helper"

class Places::DownloadTest < ActiveSupport::TestCase
  BASE = "https://download.geonames.org/export/dump/"

  def zip(files)
    Zip::OutputStream.write_buffer { |out| files.each { |name, text| out.put_next_entry(name); out.write(text) } }.string
  end

  def stub_files(archive: zip("readme.txt" => "hello", "GB.txt" => "1\tCaf\u00E9\n"))
    stub_request(:get, "#{BASE}GB.zip").to_return(body: archive)
    stub_request(:get, "#{BASE}admin2Codes.txt").to_return(body: "GB.ENG.G5\tKent\tKent\t1\n")
    stub_request(:get, "#{BASE}admin1CodesASCII.txt").to_return(body: "GB.ENG\tEngland\tEngland\t2\n")
  end

  test "gives the text of the three files, as UTF-8" do
    stub_files
    files = Places::Download.call
    assert_equal "1\tCaf\u00E9\n", files.places
    assert_equal [ "GB.ENG.G5\tKent\tKent\t1\n", "GB.ENG\tEngland\tEngland\t2\n" ], [ files.areas, files.nations ]
    assert_equal [ Encoding::UTF_8 ], files.to_h.values.map(&:encoding).uniq
  end

  test "an error response, a dropped connection and a bad archive raise Error" do
    stub_files
    stub_request(:get, "#{BASE}admin2Codes.txt").to_return(status: 503)
    assert_match(/admin2Codes.txt.*503/, assert_raises(Places::Download::Error) { Places::Download.call }.message)

    stub_request(:get, "#{BASE}admin2Codes.txt").to_timeout
    assert_raises(Places::Download::Error) { Places::Download.call }

    [ "not a zip", zip("readme.txt" => "hello") ].each do |archive|
      stub_files(archive: archive)
      assert_raises(Places::Download::Error) { Places::Download.call }
    end
  end
end
